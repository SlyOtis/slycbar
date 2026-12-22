import Foundation
import Store

public enum Index {
	public static let store = Store(Base.env["SLYCBAR_DIR"] ?? Base.home + Store.home)
}
