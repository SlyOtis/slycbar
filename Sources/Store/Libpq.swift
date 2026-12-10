import Foundation

final class Libpq {
	typealias Connect = @convention(c) (UnsafePointer<CChar>) -> OpaquePointer?
	typealias Status = @convention(c) (OpaquePointer?) -> Int32
	typealias Finish = @convention(c) (OpaquePointer?) -> Void
	typealias Message = @convention(c) (OpaquePointer?) -> UnsafeMutablePointer<CChar>?
	typealias Exec = @convention(c) (OpaquePointer?, UnsafePointer<CChar>) -> OpaquePointer?
	typealias Prepare = @convention(c) (OpaquePointer?, UnsafePointer<CChar>, UnsafePointer<CChar>, Int32, UnsafePointer<UInt32>?) -> OpaquePointer?
	typealias Prepared = @convention(c) (OpaquePointer?, UnsafePointer<CChar>, Int32, UnsafePointer<UnsafePointer<CChar>?>?, UnsafePointer<Int32>?, UnsafePointer<Int32>?, Int32) -> OpaquePointer?
	typealias Result = @convention(c) (OpaquePointer?) -> Int32
	typealias Text = @convention(c) (OpaquePointer?) -> UnsafeMutablePointer<CChar>?
	typealias Cell = @convention(c) (OpaquePointer?, Int32, Int32) -> UnsafeMutablePointer<CChar>?
	typealias Null = @convention(c) (OpaquePointer?, Int32, Int32) -> Int32
	typealias Kind = @convention(c) (OpaquePointer?, Int32) -> UInt32
	typealias Clear = @convention(c) (OpaquePointer?) -> Void

	static let shared: Libpq? = Libpq()

	let connect: Connect
	let status: Status
	let finish: Finish
	let message: Message
	let exec: Exec
	let prepare: Prepare
	let prepared: Prepared
	let state: Result
	let failure: Text
	let rows: Result
	let columns: Result
	let cell: Cell
	let null: Null
	let kind: Kind
	let changed: Text
	let clear: Clear

	init?() {
		guard let handle = dlopen(Cluster.prefix + "/lib/postgresql/libpq.5.dylib", RTLD_NOW) else { return nil }
		func symbol<T>(_ name: String) -> T? {
			dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
		}
		guard let connect: Connect = symbol("PQconnectdb"), let status: Status = symbol("PQstatus"), let finish: Finish = symbol("PQfinish"), let message: Message = symbol("PQerrorMessage"),
			let exec: Exec = symbol("PQexec"), let prepare: Prepare = symbol("PQprepare"), let prepared: Prepared = symbol("PQexecPrepared"), let state: Result = symbol("PQresultStatus"),
			let failure: Text = symbol("PQresultErrorMessage"), let rows: Result = symbol("PQntuples"), let columns: Result = symbol("PQnfields"), let cell: Cell = symbol("PQgetvalue"),
			let null: Null = symbol("PQgetisnull"), let kind: Kind = symbol("PQftype"), let changed: Text = symbol("PQcmdTuples"), let clear: Clear = symbol("PQclear") else { return nil }
		self.connect = connect
		self.status = status
		self.finish = finish
		self.message = message
		self.exec = exec
		self.prepare = prepare
		self.prepared = prepared
		self.state = state
		self.failure = failure
		self.rows = rows
		self.columns = columns
		self.cell = cell
		self.null = null
		self.kind = kind
		self.changed = changed
		self.clear = clear
	}
}

struct Reply {
	var cells: [[String?]] = []
	var types = ""
	var changed = 0
	var error: String?

	var rows: [Row] {
		let kinds = Array(types)
		return cells.map { cells in
			cells.enumerated().map { at, text -> Any? in
				guard let text else { return nil }
				switch kinds[at] {
				case "i": return Int64(text) as Any?
				case "f": return Double(text) as Any?
				case "b": return Int64(text == "t" ? 1 : 0) as Any?
				case "y": return Reply.bytes(text) as Any?
				case "z": return Reply.stamp(text) as Any?
				default: return text
				}
			}
		}
	}

	static func bytes(_ text: String) -> Data {
		var data = Data()
		var high: UInt8?
		for unit in text.utf8.dropFirst(2) {
			let digit = unit <= 57 ? unit &- 48 : unit &- 87
			if let first = high {
				data.append(first << 4 | digit)
				high = nil
			} else {
				high = digit
			}
		}
		return data
	}

	static func stamp(_ text: String) -> String {
		let parts = text.split(separator: " ", maxSplits: 1)
		guard parts.count == 2, parts[1].hasSuffix("+00") else { return text }
		return parts[0] + "T" + parts[1].prefix(8) + "Z"
	}

	static func code(_ kind: UInt32) -> Character {
		switch kind {
		case 20, 21, 23, 26: return "i"
		case 700, 701, 1700: return "f"
		case 16: return "b"
		case 17: return "y"
		case 1184: return "z"
		default: return "t"
		}
	}
}

final class Connection {
	let lib: Libpq
	let conn: OpaquePointer
	var held: [String: String] = [:]

	init?(_ info: String) {
		guard let lib = Libpq.shared, let conn = lib.connect(info) else { return nil }
		guard lib.status(conn) == 0 else {
			lib.finish(conn)
			return nil
		}
		self.lib = lib
		self.conn = conn
	}

	deinit {
		lib.finish(conn)
	}

	static func problem(_ info: String) -> String {
		guard let lib = Libpq.shared else { return "libpq is not at \(Cluster.prefix)/lib/postgresql" }
		guard let conn = lib.connect(info) else { return "no connection object" }
		defer { lib.finish(conn) }
		return lib.status(conn) == 0 ? "" : lib.message(conn).map { String(cString: $0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
	}

	private func take(_ result: OpaquePointer?) -> Reply {
		guard let result else { return Reply(error: lib.message(conn).map { String(cString: $0) } ?? "no result") }
		defer { lib.clear(result) }
		let state = lib.state(result)
		guard state == 1 || state == 2 else { return Reply(error: lib.failure(result).map { String(cString: $0) } ?? "failed") }
		var out = Reply()
		out.changed = lib.changed(result).flatMap { Int(String(cString: $0)) } ?? 0
		let width = lib.columns(result)
		out.types = String((0..<width).map { Reply.code(lib.kind(result, $0)) })
		for row in 0..<lib.rows(result) {
			out.cells.append((0..<width).map { lib.null(result, row, $0) == 1 ? nil : lib.cell(result, row, $0).map { String(cString: $0) } })
		}
		return out
	}

	func script(_ sql: String) -> Reply {
		take(lib.exec(conn, sql))
	}

	func run(_ sql: String, _ args: [String?]) -> Reply {
		if args.isEmpty {
			return script(sql)
		}
		let name: String
		if let known = held[sql] {
			name = known
		} else {
			name = "s\(held.count)"
			let made = lib.prepare(conn, name, sql, Int32(args.count), nil)
			let reply = take(made)
			guard reply.error == nil else { return reply }
			held[sql] = name
		}
		let values: [UnsafeMutablePointer<CChar>?] = args.map { $0.flatMap { strdup($0) } }
		defer { values.forEach { $0.map { free($0) } } }
		let pointers: [UnsafePointer<CChar>?] = values.map { $0.map { UnsafePointer($0) } }
		return pointers.withUnsafeBufferPointer { take(lib.prepared(conn, name, Int32(args.count), $0.baseAddress, nil, nil, 0)) }
	}

	func batch(_ steps: [(sql: String, args: [String?])]) -> Reply {
		if steps.count == 1 {
			return run(steps[0].sql, steps[0].args)
		}
		let begun = script("BEGIN")
		guard begun.error == nil else { return begun }
		var last = Reply()
		for step in steps {
			last = run(step.sql, step.args)
			guard last.error == nil else {
				_ = script("ROLLBACK")
				return last
			}
		}
		let done = script("COMMIT")
		return done.error == nil ? last : done
	}
}
