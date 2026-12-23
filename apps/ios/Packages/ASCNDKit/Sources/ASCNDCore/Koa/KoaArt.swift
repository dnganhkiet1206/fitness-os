import Foundation

/// Reads Koa's drawings before anyone needs them.
///
/// The vector data of Koa and of the room is decoded and its paths parsed once per launch, on whichever thread asks
/// first. That used to be the main thread on the first tap: about 200 ms on a Mac, longer on a phone. Calling
/// `prepare()` from a background task moves the wait there; a later caller simply finds the work done.
///
/// 23/12/2026: đọc sẵn tranh Koa và căn phòng ở luồng nền ngay sau khi mở app, để lần đầu vào phòng không khựng.
public enum KoaArt {
  public static func prepare() {
    _ = KoaPaint.plan(KoaRender.figure(KoaRender.Options()))
    var room = StudioScene.Options()
    room.look = true
    room.decor = ["window": "ocean"]
    room.omit = StudioTall.omit(room)
    _ = KoaPaint.plan(KoaRender.Element("Svg", kids: StudioScene.tree(room)))
    for layer in StudioTall.layers { _ = KoaPaint.plan(KoaRender.Element("Svg", kids: StudioTall.tree(room, layer: layer.id))) }
  }
}
