public import ASCNDCore
import Foundation
import Supabase

/// Real `RowStore`: executes a Core `RowQuery` on PostgREST — Core decides what to read, this only runs
/// it.
///
/// `RowStore` thật: thực thi một `RowQuery` của Core trên PostgREST. Core
/// quyết đọc GÌ (bảng, cột, cửa sổ — khoá bằng golden RN); ở đây chỉ dịch
/// sang supabase-swift.
public struct SupabaseRowStore: RowStore {
  private let client: SupabaseClient
  private let shared: SharedWorkoutSessions

  public init(backend: Backend) {
    self.client = backend.client
    self.shared = backend.sharedSessions
  }

  private func wrote(_ table: String) async {
    if table == "workout_sessions" { await shared.invalidateAll() }
  }

  public func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
    do {
      var filtered = client.table(q.table).select(q.columns)
      for f in q.filters { filtered = Self.apply(f, filtered) }
      var t: PostgrestTransformBuilder = filtered
      if let o = q.order { t = t.order(o.column, ascending: o.ascending) }
      if let o = q.offset, let l = q.limit {
        t = t.range(from: o, to: o + l - 1)
      } else if let l = q.limit {
        t = t.limit(l)
      }
      let rows: [JSONValue] = try await t.execute().value
      switch q.mode {
      case .many: return rows
      case .maybeSingle: return Array(rows.prefix(1))
      case .single:
        // `.single()` của PostgREST: không đúng một hàng là lỗi `PGRST116`.
        guard rows.count == 1 else { throw RowStoreError(code: "PGRST116", message: "\(rows.count) rows") }
        return rows
      }
    } catch {
      throw Self.wrap(error)
    }
  }

  public func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {
    do {
      try await client.table(table).insert(row).execute()
      await wrote(table)
    } catch {
      throw Self.wrap(error)
    }
  }

  public func update(
    _ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]
  ) async throws(RowStoreError) -> Int {
    do {
      var q = try client.table(table).update(row)
      for f in filters { q = Self.apply(f, q) }
      let touched: [JSONValue] = try await q.select("id").execute().value
      await wrote(table)
      return touched.count
    } catch {
      throw Self.wrap(error)
    }
  }

  public func upsert(_ table: String, _ rows: [[String: JSONValue]], onConflict: String) async throws(RowStoreError) {
    do {
      try await client.table(table).upsert(rows, onConflict: onConflict).execute()
      await wrote(table)
    } catch {
      throw Self.wrap(error)
    }
  }

  public func delete(_ table: String, where filters: [RowQuery.Filter]) async throws(RowStoreError) {
    // Không có điều kiện nào thì không bao giờ gửi: PostgREST sẽ xoá cả bảng của người dùng.
    guard !filters.isEmpty else { throw RowStoreError(code: nil, message: "delete cần điều kiện") }
    do {
      try await filters.reduce(client.table(table).delete()) { Self.apply($1, $0) }.execute()
      await wrote(table)
    } catch {
      throw Self.wrap(error)
    }
  }

  static func apply(_ f: RowQuery.Filter, _ q: PostgrestFilterBuilder) -> PostgrestFilterBuilder {
    switch f {
    case .eq(let c, let v): q.eq(c, value: value(v))
    case .gte(let c, let v): q.gte(c, value: value(v))
    case .lt(let c, let v): q.lt(c, value: value(v))
    case .lte(let c, let v): q.lte(c, value: value(v))
    case .or(let filters): q.or(filters)
    }
  }

  /// Giá trị bộ lọc như PostgREST nhận trên URL (`taken=eq.true`).
  static func value(_ v: JSONValue) -> String {
    switch v {
    case .string(let s): s
    case .bool(let b): b ? "true" : "false"
    case .number(let n): n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
    case .null: "null"
    case .array, .object: ""
    }
  }

  static func wrap(_ error: any Error) -> RowStoreError {
    if let e = error as? RowStoreError { return e }
    if let e = error as? PostgrestError { return RowStoreError(code: e.code, message: e.message) }
    return RowStoreError(code: nil, message: "\(error)", neverSent: NetworkFailure.neverSent(error))
  }
}
