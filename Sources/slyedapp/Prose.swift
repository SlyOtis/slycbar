import AppKit
import SwiftUI

enum Prose {
	struct Region {
		enum Kind { case front, fence, math, comment, table }
		let kind: Kind
		let range: NSRange
		let body: NSRange
		let lang: String
		let inner: [Region]
	}

	static let exts: Set<String> = ["md", "markdown", "mdx"]
	static let dim = Sheet.tone(0x7a7e85)
	static let mark = Sheet.tone(0x9aa0a8)
	static let heading = Sheet.tone(0x57c1c8)
	static let keyword = Sheet.tone(0xcf8e6d)
	static let literal = Sheet.tone(0x6aab73)
	static let link = Sheet.tone(0x56a8f5)
	static let name = Sheet.tone(0xc9a26d)
	static let tag = Sheet.tone(0xd5b778)
	static let constant = Sheet.tone(0xc77dbb)
	static let number = Sheet.tone(0x2aacb8)
	static let escape = Sheet.tone(0x42c3d4)
	static let emphasis = Sheet.tone(0xb3ae60)
	static let hot = Sheet.tone(0xe8bf6a)
	static let plain = Sheet.tone(0xa9b7c6)

	static func space(_ c: unichar) -> Bool {
		c == 32 || c == 9 || c == 13
	}

	static func alnum(_ c: unichar) -> Bool {
		c >= 128 || (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
	}

	static func letter(_ c: unichar) -> Bool {
		(c >= 65 && c <= 90) || (c >= 97 && c <= 122)
	}

	static func slug(_ c: unichar) -> Bool {
		(c >= 48 && c <= 57) || (c >= 97 && c <= 122)
	}

	static func fences(_ regions: [Region]) -> [Region] {
		regions.flatMap { $0.kind == .fence ? [$0] + fences($0.inner) : [] }
	}

	static func scan(_ whole: NSString, _ range: NSRange, _ front: Bool) -> [Region] {
		var out: [Region] = []
		let size = range.location + range.length
		var at = range.location
		var head = front
		var prior = -1
		var dollars = true
		let ends: (Int) -> Int = { from in
			var e = from
			while e < size, whole.character(at: e) != 10 { e += 1 }
			return e
		}
		let trim: (Int, Int) -> String = { from, to in
			whole.substring(with: NSRange(location: from, length: to - from)).trimmingCharacters(in: .whitespacesAndNewlines)
		}
		lines: while at < size {
			let eol = ends(at)
			let next = min(size, eol + 1)
			let before = prior
			prior = -1
			var p = at
			while p < eol, whole.ch(p) == 32 || whole.ch(p) == 9 { p += 1 }
			let c = whole.ch(p)
			if head {
				head = false
				if trim(at, eol) == "---" {
					var stop = next
					while stop < size {
						let e = ends(stop)
						let t = trim(stop, e)
						if t == "---" || t == "..." {
							let after = min(size, e + 1)
							out.append(Region(kind: .front, range: NSRange(location: at, length: after - at), body: NSRange(location: next, length: stop - next), lang: "yaml", inner: []))
							at = after
							continue lines
						}
						stop = min(size, e + 1)
					}
				}
			}
			if c == 96 || c == 126 {
				var run = p
				while run < eol, whole.ch(run) == c { run += 1 }
				let tick = whole.range(of: "`", options: .literal, range: NSRange(location: run, length: eol - run)).location
				if run - p >= 3, c == 126 || tick == NSNotFound {
					var word = String(trim(run, eol).prefix { $0 != " " && $0 != "\t" && $0 != "{" }).lowercased()
					if word == "curl" {
						word = "sh"
					}
					var shut = size
					var after = size
					var stop = next
					while stop < size {
						let e = ends(stop)
						var q = stop
						while q < e, whole.ch(q) == 32 || whole.ch(q) == 9 { q += 1 }
						var r = q
						while r < e, whole.ch(r) == c { r += 1 }
						if r - q >= run - p, trim(r, e).isEmpty {
							shut = stop
							after = min(size, e + 1)
							break
						}
						stop = min(size, e + 1)
					}
					let body = NSRange(location: next, length: shut - next)
					out.append(Region(kind: .fence, range: NSRange(location: at, length: after - at), body: body, lang: word, inner: exts.contains(word) ? scan(whole, body, true) : []))
					at = after
					continue lines
				}
			}
			if c == 36, dollars, whole.ch(p + 1) == 36 {
				let tail = trim(p + 2, eol)
				if !(tail.hasSuffix("$$") && tail.count > 2) {
					var stop = next
					var after = -1
					while stop < size {
						let e = ends(stop)
						if trim(stop, e).hasSuffix("$$") {
							after = min(size, e + 1)
							break
						}
						stop = min(size, e + 1)
					}
					if after >= 0 {
						out.append(Region(kind: .math, range: NSRange(location: at, length: after - at), body: NSRange(location: next, length: after - next), lang: "", inner: []))
						at = after
						continue lines
					}
					dollars = false
				}
			}
			if c == 60, p + 4 <= eol, whole.ch(p + 1) == 33, whole.ch(p + 2) == 45, whole.ch(p + 3) == 45 {
				let close = whole.range(of: "-->", options: .literal, range: NSRange(location: p + 4, length: size - p - 4))
				if close.location == NSNotFound || close.location >= eol {
					let after = close.location == NSNotFound ? size : min(size, ends(close.location) + 1)
					out.append(Region(kind: .comment, range: NSRange(location: at, length: after - at), body: NSRange(location: at, length: after - at), lang: "", inner: []))
					at = after
					continue lines
				}
			}
			if before >= 0 {
				var dash = false
				var pipe = false
				var cells = true
				for j in p..<eol {
					let d = whole.ch(j)
					if d == 45 {
						dash = true
					} else if d == 124 {
						pipe = true
					} else if d != 58 && !space(d) {
						cells = false
						break
					}
				}
				if dash, pipe, cells {
					var stop = next
					while stop < size {
						let e = ends(stop)
						if trim(stop, e).isEmpty || whole.range(of: "|", options: .literal, range: NSRange(location: stop, length: e - stop)).location == NSNotFound { break }
						stop = min(size, e + 1)
					}
					out.append(Region(kind: .table, range: NSRange(location: before, length: stop - before), body: NSRange(location: at, length: next - at), lang: "", inner: []))
					at = stop
					continue lines
				}
			}
			if p < eol, whole.range(of: "|", options: .literal, range: NSRange(location: p, length: eol - p)).location != NSNotFound {
				prior = at
			}
			at = next
		}
		return out
	}

	static func tones(_ whole: NSString, _ range: NSRange, _ regions: [Region], _ each: (NSRange, NSColor) -> Void) {
		let size = range.location + range.length
		var at = range.location
		var low = 0
		var high = regions.count
		while low < high {
			let mid = (low + high) / 2
			if regions[mid].range.location + regions[mid].range.length <= at {
				low = mid + 1
			} else {
				high = mid
			}
		}
		var n = low
		while at < size {
			if n < regions.count, regions[n].range.location <= at {
				let stop = min(size, regions[n].range.location + regions[n].range.length)
				fill(whole, regions[n], NSRange(location: at, length: stop - at), each)
				at = stop
				n += 1
				continue
			}
			let row = whole.lineRange(for: NSRange(location: at, length: 0))
			if row.length < 4000 {
				line(whole, row, each)
			}
			at = row.location + max(1, row.length)
		}
	}

	static func fill(_ whole: NSString, _ region: Region, _ part: NSRange, _ each: (NSRange, NSColor) -> Void) {
		let size = part.location + part.length
		var at = part.location
		let end = region.range.location + region.range.length
		switch region.kind {
		case .comment:
			each(part, dim)
		case .math:
			while at < size {
				let row = whole.lineRange(for: NSRange(location: at, length: 0))
				each(row, constant)
				if row.location == region.range.location {
					let hit = whole.range(of: "$$", options: .literal, range: row)
					if hit.location != NSNotFound {
						each(hit, dim)
					}
				}
				if row.location + row.length == end {
					let hit = whole.range(of: "$$", options: [.literal, .backwards], range: row)
					if hit.location != NSNotFound {
						each(hit, dim)
					}
				}
				at = row.location + max(1, row.length)
			}
		case .front:
			while at < size {
				let row = whole.lineRange(for: NSRange(location: at, length: 0))
				if row.location == region.range.location || row.location + row.length == end {
					each(row, dim)
				} else if row.length < 4000 {
					Sheet.tones(whole, row, region.lang, false, each)
				}
				at = row.location + max(1, row.length)
			}
		case .table:
			while at < size {
				let row = whole.lineRange(for: NSRange(location: at, length: 0))
				if row.location == region.body.location {
					each(row, dim)
				} else if row.length < 4000 {
					var stop = row.location + row.length
					while stop > row.location, whole.ch(stop - 1) == 10 || whole.ch(stop - 1) == 13 { stop -= 1 }
					var from = row.location
					var cut = row.location
					while cut <= stop {
						if cut == stop || (whole.ch(cut) == 124 && whole.ch(cut - 1) != 92) {
							if cut < stop {
								each(NSRange(location: cut, length: 1), dim)
							}
							var a = from
							var b = cut
							while a < b, space(whole.ch(a)) { a += 1 }
							while b > a, space(whole.ch(b - 1)) { b -= 1 }
							if b > a {
								if row.location == region.range.location {
									each(NSRange(location: a, length: b - a), heading)
								}
								inline(whole, a, b, each)
							}
							from = cut + 1
						}
						cut += 1
					}
				}
				at = row.location + max(1, row.length)
			}
		case .fence:
			let body = region.body
			let open = NSRange(location: region.range.location, length: body.location - region.range.location)
			let shut = NSRange(location: body.location + body.length, length: end - body.location - body.length)
			if NSIntersectionRange(part, open).length > 0 {
				var p = open.location
				var eol = open.location + open.length
				while eol > p, whole.ch(eol - 1) == 10 || whole.ch(eol - 1) == 13 { eol -= 1 }
				while p < eol, space(whole.ch(p)) { p += 1 }
				each(NSRange(location: p, length: eol - p), dim)
				let brace = whole.range(of: "{", options: .literal, range: NSRange(location: p, length: eol - p))
				if brace.location != NSNotFound, let stop = braces(whole, brace.location, eol) {
					_ = object(whole, brace.location, stop, each)
				}
			}
			let inside = NSIntersectionRange(part, body)
			if inside.length > 0 {
				if exts.contains(region.lang) {
					tones(whole, inside, region.inner, each)
				} else if Grammar.pair(region.lang) == nil {
					if Sheet.lingo[region.lang] != nil || Sheet.keyed.contains(region.lang) || Sheet.hashed.contains(region.lang) {
						let floor = max(body.location, inside.location - 20000)
						let back = NSRange(location: floor, length: inside.location - floor)
						let opened = whole.range(of: "/*", options: [.literal, .backwards], range: back)
						let closed = whole.range(of: "*/", options: [.literal, .backwards], range: back)
						var comment = opened.location != NSNotFound && (closed.location == NSNotFound || closed.location < opened.location)
						var row = inside.location
						while row < inside.location + inside.length {
							let found = whole.lineRange(for: NSRange(location: row, length: 0))
							if found.length < 4000 {
								comment = Sheet.tones(whole, found, region.lang, comment, each)
							}
							row = found.location + max(1, found.length)
						}
					} else {
						each(inside, plain)
					}
				}
			}
			let closing = NSIntersectionRange(part, shut)
			if closing.length > 0 {
				each(closing, dim)
			}
		}
	}

	static func line(_ whole: NSString, _ row: NSRange, _ each: (NSRange, NSColor) -> Void) {
		var eol = row.location + row.length
		while eol > row.location, whole.ch(eol - 1) == 10 || whole.ch(eol - 1) == 13 { eol -= 1 }
		var i = row.location
		while i < eol, space(whole.ch(i)) { i += 1 }
		guard i < eol else { return }
		let c = whole.ch(i)
		if c == 45 || c == 42 || c == 95 {
			var j = i
			var count = 0
			while j < eol, whole.ch(j) == c || space(whole.ch(j)) {
				if whole.ch(j) == c {
					count += 1
				}
				j += 1
			}
			if j == eol, count >= 3 {
				each(NSRange(location: i, length: eol - i), dim)
				return
			}
		}
		if c == 61 {
			var j = i
			while j < eol, whole.ch(j) == 61 { j += 1 }
			while j < eol, space(whole.ch(j)) { j += 1 }
			if j == eol {
				each(NSRange(location: i, length: eol - i), dim)
				return
			}
		}
		if c == 36, whole.ch(i + 1) == 36 {
			var e = eol
			while e > i, space(whole.ch(e - 1)) { e -= 1 }
			if e - i > 4, whole.ch(e - 1) == 36, whole.ch(e - 2) == 36 {
				each(NSRange(location: i, length: e - i), constant)
				each(NSRange(location: i, length: 2), dim)
				each(NSRange(location: e - 2, length: 2), dim)
				return
			}
		}
		var quoted = false
		var listed = false
		while i < eol {
			let d = whole.ch(i)
			if d == 62 {
				each(NSRange(location: i, length: 1), dim)
				i += 1
				quoted = true
				while i < eol, space(whole.ch(i)) { i += 1 }
				continue
			}
			var after = -1
			var role = keyword
			if (d == 45 || d == 42 || d == 43) && (i + 1 >= eol || space(whole.ch(i + 1))) {
				after = i + 1
			} else if d >= 48 && d <= 57 {
				var j = i
				while j < eol, whole.ch(j) >= 48, whole.ch(j) <= 57 {
					while j < eol, whole.ch(j) >= 48, whole.ch(j) <= 57 { j += 1 }
					let m = whole.ch(j)
					guard j < eol, m == 46 || m == 41 else { break }
					if j + 1 >= eol || space(whole.ch(j + 1)) {
						after = j + 1
						role = number
						break
					}
					guard m == 46, whole.ch(j + 1) >= 48, whole.ch(j + 1) <= 57 else { break }
					j += 1
				}
			}
			guard after > 0 else { break }
			each(NSRange(location: i, length: after - i), role)
			i = after
			listed = true
			while i < eol, space(whole.ch(i)) { i += 1 }
			if i + 2 < eol, whole.ch(i) == 91, whole.ch(i + 2) == 93, whole.ch(i + 1) == 32 || whole.ch(i + 1) == 120 || whole.ch(i + 1) == 88, i + 3 >= eol || space(whole.ch(i + 3)) {
				each(NSRange(location: i, length: 3), constant)
				i += 3
				while i < eol, space(whole.ch(i)) { i += 1 }
			}
		}
		guard i < eol else { return }
		let d = whole.ch(i)
		if d == 35 {
			var n = 0
			while i + n < eol, whole.ch(i + n) == 35 { n += 1 }
			if n <= 6, i + n == eol || space(whole.ch(i + n)) {
				each(NSRange(location: i, length: n), dim)
				var te = eol
				while te > i + n, space(whole.ch(te - 1)) { te -= 1 }
				var k = te
				while k > i + n, whole.ch(k - 1) == 35 { k -= 1 }
				if k < te, k > i + n, space(whole.ch(k - 1)) {
					each(NSRange(location: k, length: te - k), dim)
					te = k
					while te > i + n, space(whole.ch(te - 1)) { te -= 1 }
				}
				var ts = i + n
				while ts < te, space(whole.ch(ts)) { ts += 1 }
				if ts < te {
					each(NSRange(location: ts, length: te - ts), heading)
					inline(whole, ts, te, each)
				}
				return
			}
		}
		if d == 58 {
			var k = 0
			while i + k < eol, whole.ch(i + k) == 58 { k += 1 }
			var j = i + k
			while j < eol, space(whole.ch(j)) { j += 1 }
			let ns = j
			while j < eol, alnum(whole.ch(j)) || whole.ch(j) == 45 || whole.ch(j) == 95 { j += 1 }
			if k >= 3, ns == eol {
				each(NSRange(location: i, length: k), keyword)
				return
			}
			if j > ns, k >= 3 || (k == 2 && ns == i + k && whole.substring(with: NSRange(location: ns, length: j - ns)) == "tab") {
				each(NSRange(location: i, length: k), keyword)
				each(NSRange(location: ns, length: j - ns), keyword)
				var rs = j
				while rs < eol, space(whole.ch(rs)) { rs += 1 }
				var re = eol
				while re > rs, space(whole.ch(re - 1)) { re -= 1 }
				let brace = whole.range(of: "{", options: .literal, range: NSRange(location: rs, length: re - rs))
				if brace.location != NSNotFound, let stop = braces(whole, brace.location, re), object(whole, brace.location, stop, each) {
					re = brace.location
					while re > rs, space(whole.ch(re - 1)) { re -= 1 }
				}
				if re > rs {
					each(NSRange(location: rs, length: re - rs), literal)
				}
				return
			}
			if k == 1, !quoted, !listed, i + 1 < eol, space(whole.ch(i + 1)) {
				each(NSRange(location: i, length: 1), keyword)
				inline(whole, i + 1, eol, each)
				return
			}
		}
		if d == 42, whole.ch(i + 1) == 91 {
			let close = whole.range(of: "]:", options: .literal, range: NSRange(location: i + 2, length: eol - i - 2))
			if close.location != NSNotFound {
				each(NSRange(location: i, length: 2), dim)
				each(NSRange(location: i + 2, length: close.location - i - 2), name)
				each(close, dim)
				inline(whole, close.location + 2, eol, each)
				return
			}
		}
		if d == 91, let close = fold(whole, i + 1, eol, 91, 93), close + 1 < eol, whole.ch(close + 1) == 58, close + 2 >= eol || space(whole.ch(close + 2)) {
			if whole.ch(i + 1) == 94 {
				each(NSRange(location: i, length: close + 2 - i), constant)
				inline(whole, close + 2, eol, each)
				return
			}
			each(NSRange(location: i, length: 1), mark)
			each(NSRange(location: i + 1, length: close - i - 1), link)
			each(NSRange(location: close, length: 2), mark)
			var k = close + 2
			while k < eol, space(whole.ch(k)) { k += 1 }
			let us = k
			if whole.ch(k) == 60 {
				while k < eol, whole.ch(k) != 62 { k += 1 }
				k = min(eol, k + 1)
			} else {
				while k < eol, !space(whole.ch(k)) { k += 1 }
			}
			each(NSRange(location: us, length: k - us), escape)
			while k < eol, space(whole.ch(k)) { k += 1 }
			if k < eol {
				each(NSRange(location: k, length: eol - k), literal)
			}
			return
		}
		var tone: NSColor? = quoted ? mark : nil
		let upto = row.location + row.length
		if !quoted, !listed, d != 60, upto < whole.length {
			let ahead = whole.lineRange(for: NSRange(location: upto, length: 0))
			var q = ahead.location
			var e = ahead.location + ahead.length
			while e > q, whole.ch(e - 1) == 10 || whole.ch(e - 1) == 13 { e -= 1 }
			while q < e, space(whole.ch(q)) { q += 1 }
			if q < e {
				let u = whole.ch(q)
				if u == 61 || u == 45 {
					var r = q
					while r < e, whole.ch(r) == u { r += 1 }
					var s = r
					while s < e, space(whole.ch(s)) { s += 1 }
					if s == e, u == 61 || r - q >= 2 {
						tone = heading
					}
				} else if u == 58, space(whole.ch(q + 1)) {
					tone = name
				}
			}
		}
		if let tone {
			each(NSRange(location: i, length: eol - i), tone)
		}
		inline(whole, i, eol, each)
	}

	static func inline(_ whole: NSString, _ from: Int, _ to: Int, _ each: (NSRange, NSColor) -> Void) {
		var j = from
		while j < to {
			let c = whole.ch(j)
			let last: unichar = j > from ? whole.ch(j - 1) : 32
			let after: unichar = j + 1 < to ? whole.ch(j + 1) : 32
			if c == 92 {
				if j + 1 < to {
					each(NSRange(location: j, length: 2), escape)
				}
				j += 2
			} else if c == 96 {
				let span = ticks(whole, j, to)
				if span.close >= 0 {
					each(NSRange(location: j, length: span.close + span.run - j), literal)
					each(NSRange(location: j, length: span.run), dim)
					each(NSRange(location: span.close, length: span.run), dim)
					j = span.close + span.run
				} else {
					j += span.run
				}
			} else if c == 60 {
				j = markup(whole, j, to, each) ?? j + 1
			} else if c == 91 || (c == 33 && after == 91) {
				let image = c == 33
				let open = image ? j + 1 : j
				if !image, whole.ch(open + 1) == 94, let close = fold(whole, open + 1, to, 91, 93) {
					each(NSRange(location: open, length: close + 1 - open), constant)
					j = close + 1
				} else if let close = fold(whole, open + 1, to, 91, 93) {
					var next = close + 1
					var linked = false
					if next < to, whole.ch(next) == 40, let stop = target(whole, next, to, each) {
						next = stop
						linked = true
					} else if next < to, whole.ch(next) == 91, let tail = fold(whole, next + 1, to, 91, 93) {
						each(NSRange(location: next, length: tail + 1 - next), name)
						next = tail + 1
						linked = true
					}
					if linked {
						each(NSRange(location: j, length: open + 1 - j), mark)
						each(NSRange(location: open + 1, length: close - open - 1), image ? name : link)
						each(NSRange(location: close, length: 1), mark)
						inline(whole, open + 1, close, each)
						j = next
					} else {
						j = open + 1
					}
				} else {
					j = open + 1
				}
			} else if c == 42 || c == 95 || c == 61 || c == 126 || c == 94 || c == 43 {
				var k = j
				while k < to, whole.ch(k) == c { k += 1 }
				let n = k - j
				let kind = (c == 42 || c == 95) && n <= 3 || (c == 126 || c == 94) && n <= 2 || (c == 61 || c == 43) && n == 2
				if c == 94, n == 1, whole.ch(k) == 91, k < to, let close = fold(whole, k + 1, to, 91, 93) {
					each(NSRange(location: j, length: 2), constant)
					each(NSRange(location: close, length: 1), constant)
					j += 2
				} else if kind, k < to, !space(whole.ch(k)), c != 95 || !alnum(last), case let end = closer(whole, k, to, c, n), end >= 0 {
					var valid = true
					for m in k..<end {
						let d = whole.ch(m)
						if (c == 126 || c == 94) && n == 1 && space(d) {
							valid = false
						}
						if c == 43 && !(alnum(d) || d == 43 || d == 45 || space(d)) {
							valid = false
						}
					}
					if valid {
						let all = NSRange(location: j, length: end + n - j)
						let inner = NSRange(location: k, length: end - k)
						if c == 42 || c == 95 {
							each(NSRange(location: j, length: n), dim)
							each(NSRange(location: end, length: n), dim)
							each(inner, n == 1 ? emphasis : name)
							inline(whole, k, end, each)
						} else if c == 126 && n == 2 {
							each(all, dim)
						} else if c == 126 || (c == 94 && n == 1) {
							each(all, number)
						} else if c == 94 {
							each(all, literal)
						} else if c == 61 {
							each(all, hot)
						} else {
							each(all, escape)
						}
						j = end + n
					} else {
						j = k
					}
				} else {
					j = k
				}
			} else if c == 36, after != 36, after != 32, j + 1 < to {
				var m = j + 1
				var hit = -1
				while m < to {
					let d = whole.ch(m)
					if d == 92 {
						m += 2
						continue
					}
					if d == 36 {
						hit = m
						break
					}
					m += 1
				}
				if hit > j + 1, !space(whole.ch(hit - 1)), whole.ch(hit + 1) < 48 || whole.ch(hit + 1) > 57 {
					each(NSRange(location: j, length: hit + 1 - j), constant)
					j = hit + 1
				} else {
					j += 1
				}
			} else if c == 58, !alnum(last), slug(after) {
				var k = j + 1
				while k < to, slug(whole.ch(k)) || (whole.ch(k) == 45 && slug(whole.ch(k + 1))) { k += 1 }
				if k < to, whole.ch(k) == 58 {
					each(NSRange(location: j, length: k + 1 - j), escape)
					j = k + 1
				} else {
					j += 1
				}
			} else if c == 104, !alnum(last), j + 8 < to, whole.range(of: "http", options: [.anchored, .literal], range: NSRange(location: j, length: 4)).location != NSNotFound {
				var k = j + 4
				if whole.ch(k) == 115 {
					k += 1
				}
				if whole.ch(k) == 58, whole.ch(k + 1) == 47, whole.ch(k + 2) == 47 {
					k += 3
					while k < to, !space(whole.ch(k)), whole.ch(k) != 60, whole.ch(k) != 62, whole.ch(k) != 41, whole.ch(k) != 93, whole.ch(k) != 34 { k += 1 }
					while k > j, [46, 44, 59, 58, 33, 63].contains(whole.ch(k - 1)) { k -= 1 }
					each(NSRange(location: j, length: k - j), escape)
					j = k
				} else {
					j += 1
				}
			} else if c == 123, let stop = braces(whole, j, to), j == from || [41, 93, 96, 42, 95, 58].contains(last) || (space(last) && whole.substring(with: NSRange(location: stop, length: to - stop)).allSatisfy({ $0 == " " || $0 == "\t" })), object(whole, j, stop, each) {
				j = stop
			} else {
				j += 1
			}
		}
	}

	static func ticks(_ whole: NSString, _ at: Int, _ to: Int) -> (run: Int, close: Int) {
		var k = at
		while k < to, whole.ch(k) == 96 { k += 1 }
		let run = k - at
		var m = k
		while m < to {
			if whole.ch(m) == 96 {
				var n = m
				while n < to, whole.ch(n) == 96 { n += 1 }
				if n - m == run {
					return (run, m)
				}
				m = n
			} else {
				m += 1
			}
		}
		return (run, -1)
	}

	static func closer(_ whole: NSString, _ from: Int, _ to: Int, _ c: unichar, _ n: Int) -> Int {
		var j = from
		while j < to {
			let d = whole.ch(j)
			if d == 92 {
				j += 2
			} else if d == 96 {
				let span = ticks(whole, j, to)
				j = span.close >= 0 ? span.close + span.run : j + span.run
			} else if d == c {
				var r = j
				while r < to, whole.ch(r) == c { r += 1 }
				if r - j == n, !space(whole.ch(j - 1)), c != 95 || !(r < to && alnum(whole.ch(r))) {
					return j
				}
				j = r
			} else {
				j += 1
			}
		}
		return -1
	}

	static func fold(_ whole: NSString, _ from: Int, _ to: Int, _ open: unichar, _ close: unichar) -> Int? {
		var depth = 0
		var j = from
		while j < to {
			let c = whole.ch(j)
			if c == 92 {
				j += 2
				continue
			}
			if c == open {
				depth += 1
			} else if c == close {
				if depth == 0 {
					return j
				}
				depth -= 1
			}
			j += 1
		}
		return nil
	}

	static func braces(_ whole: NSString, _ at: Int, _ to: Int) -> Int? {
		var depth = 0
		var quoted = false
		var j = at
		while j < to {
			let c = whole.ch(j)
			if c == 92 {
				j += 2
				continue
			}
			if c == 34 {
				quoted.toggle()
			} else if !quoted {
				if c == 123 {
					depth += 1
				} else if c == 125 {
					depth -= 1
					if depth == 0 {
						return j + 1
					}
				}
			}
			j += 1
		}
		return nil
	}

	static func object(_ whole: NSString, _ at: Int, _ end: Int, _ each: (NSRange, NSColor) -> Void) -> Bool {
		var k = at + 1
		while k < end - 1, space(whole.ch(k)) { k += 1 }
		guard k < end - 1 else { return false }
		let c = whole.ch(k)
		var m = k
		while m < end - 1, alnum(whole.ch(m)) || whole.ch(m) == 45 || whole.ch(m) == 95 || whole.ch(m) == 58 { m += 1 }
		if c == 34 {
			each(NSRange(location: at, length: 1), mark)
			each(NSRange(location: end - 1, length: 1), mark)
			Sheet.tones(whole, NSRange(location: at + 1, length: end - at - 2), "json", false, each)
			return true
		}
		guard c == 46 || c == 35 || (m > k && m < end - 1 && whole.ch(m) == 61) else { return false }
		each(NSRange(location: at, length: 1), mark)
		each(NSRange(location: end - 1, length: 1), mark)
		var j = k
		while j < end - 1 {
			let t = whole.ch(j)
			if space(t) {
				j += 1
				continue
			}
			let s = j
			if t == 46 || t == 35 {
				j += 1
				while j < end - 1, !space(whole.ch(j)) { j += 1 }
				each(NSRange(location: s, length: j - s), heading)
			} else {
				while j < end - 1, !space(whole.ch(j)), whole.ch(j) != 61 { j += 1 }
				if j < end - 1, whole.ch(j) == 61 {
					each(NSRange(location: s, length: j - s), name)
					each(NSRange(location: j, length: 1), mark)
					j += 1
					let vs = j
					if j < end - 1, whole.ch(j) == 34 {
						j += 1
						while j < end - 1, whole.ch(j) != 34 { j += 1 }
						j = min(end - 1, j + 1)
					} else {
						while j < end - 1, !space(whole.ch(j)) { j += 1 }
					}
					each(NSRange(location: vs, length: j - vs), literal)
				}
			}
		}
		return true
	}

	static func target(_ whole: NSString, _ at: Int, _ to: Int, _ each: (NSRange, NSColor) -> Void) -> Int? {
		var k = at + 1
		while k < to, space(whole.ch(k)) { k += 1 }
		let us = k
		if whole.ch(k) == 60 {
			while k < to, whole.ch(k) != 62 { k += 1 }
			guard k < to else { return nil }
			k += 1
		} else {
			var depth = 0
			while k < to {
				let c = whole.ch(k)
				if c == 92 {
					k += 2
					continue
				}
				if space(c) {
					break
				}
				if c == 40 {
					depth += 1
				} else if c == 41 {
					if depth == 0 {
						break
					}
					depth -= 1
				}
				k += 1
			}
		}
		let ue = min(k, to)
		while k < to, space(whole.ch(k)) { k += 1 }
		var title: NSRange?
		if k < to, whole.ch(k) == 34 || whole.ch(k) == 39 || whole.ch(k) == 40 {
			let q: unichar = whole.ch(k) == 40 ? 41 : whole.ch(k)
			let ts = k
			k += 1
			while k < to, whole.ch(k) != q { k += whole.ch(k) == 92 ? 2 : 1 }
			guard k < to else { return nil }
			k += 1
			title = NSRange(location: ts, length: k - ts)
			while k < to, space(whole.ch(k)) { k += 1 }
		}
		guard k < to, whole.ch(k) == 41 else { return nil }
		each(NSRange(location: at, length: 1), mark)
		each(NSRange(location: k, length: 1), mark)
		if ue > us {
			each(NSRange(location: us, length: ue - us), escape)
		}
		if let title {
			each(title, literal)
		}
		return k + 1
	}

	static func markup(_ whole: NSString, _ at: Int, _ to: Int, _ each: (NSRange, NSColor) -> Void) -> Int? {
		guard at + 1 < to else { return nil }
		let d = whole.ch(at + 1)
		if d == 33 {
			guard at + 3 < to, whole.ch(at + 2) == 45, whole.ch(at + 3) == 45 else { return nil }
			let close = whole.range(of: "-->", options: .literal, range: NSRange(location: at + 4, length: to - at - 4))
			let end = close.location == NSNotFound ? to : close.location + 3
			each(NSRange(location: at, length: end - at), dim)
			return end
		}
		var m = at + 1
		while m < to, !space(whole.ch(m)), whole.ch(m) != 60, whole.ch(m) != 62 { m += 1 }
		if m < to, whole.ch(m) == 62, m > at + 1 {
			let body = NSRange(location: at + 1, length: m - at - 1)
			let colon = whole.range(of: ":", options: .literal, range: body).location
			let mail = whole.range(of: "@", options: .literal, range: body).location
			if (letter(d) && colon != NSNotFound && colon - at >= 3) || (mail != NSNotFound && colon == NSNotFound) {
				each(NSRange(location: at, length: 1), mark)
				each(body, escape)
				each(NSRange(location: m, length: 1), mark)
				return m + 1
			}
		}
		var k = at + 1
		if d == 47 {
			k += 1
		}
		guard k < to, letter(whole.ch(k)) else { return nil }
		each(NSRange(location: at, length: k - at), mark)
		let ns = k
		while k < to, alnum(whole.ch(k)) || whole.ch(k) == 58 || whole.ch(k) == 46 || whole.ch(k) == 45 || whole.ch(k) == 95 { k += 1 }
		each(NSRange(location: ns, length: k - ns), tag)
		while k < to {
			let e = whole.ch(k)
			if space(e) {
				k += 1
			} else if e == 62 {
				each(NSRange(location: k, length: 1), mark)
				return k + 1
			} else if e == 47 {
				each(NSRange(location: k, length: 1), mark)
				k += 1
			} else if e == 123 {
				k = braces(whole, k, to) ?? k + 1
			} else {
				let s = k
				while k < to, !space(whole.ch(k)), whole.ch(k) != 61, whole.ch(k) != 62, whole.ch(k) != 47, whole.ch(k) != 34, whole.ch(k) != 39, whole.ch(k) != 123 { k += 1 }
				if k == s {
					k += 1
					continue
				}
				each(NSRange(location: s, length: k - s), name)
				var w = k
				while w < to, space(whole.ch(w)) { w += 1 }
				if w < to, whole.ch(w) == 61 {
					each(NSRange(location: w, length: 1), mark)
					k = w + 1
					while k < to, space(whole.ch(k)) { k += 1 }
					let vs = k
					if k < to, whole.ch(k) == 34 || whole.ch(k) == 39 {
						let q = whole.ch(k)
						k += 1
						while k < to, whole.ch(k) != q { k += 1 }
						k = min(to, k + 1)
						each(NSRange(location: vs, length: k - vs), literal)
					} else if k < to, whole.ch(k) == 123 {
						k = braces(whole, k, to) ?? to
					} else {
						while k < to, !space(whole.ch(k)), whole.ch(k) != 62 { k += 1 }
						each(NSRange(location: vs, length: k - vs), literal)
					}
				}
			}
		}
		return k
	}
}
