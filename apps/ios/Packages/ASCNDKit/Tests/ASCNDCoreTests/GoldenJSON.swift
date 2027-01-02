import ASCNDCore

/// Reading helpers shared by the golden tests.
enum GoldenJSON {
  static func array(_ v: JSONValue?) -> [JSONValue] {
    if case .array(let a)? = v { return a }
    return []
  }
}
