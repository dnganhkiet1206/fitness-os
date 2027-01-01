// Draws the brand symbols that carry Koa's head and writes them as SF-Symbol templates.
//
//   swift tools/koa-symbols/gen.swift ASCND/Resources/Assets.xcassets/KoaSymbols [preview.png]
//
// Biểu tượng thương hiệu có Koa (Kiệt 01/01/2027). Đầu lấy theo logo: hai tai tròn, mũi to, hai mắt chấm, không vẽ lông.
// Khuôn của SF Symbols nên cỡ, độ đậm dòng chữ và màu theo chữ bên cạnh như icon của Apple. Toạ độ: ô 100 × 100, y xuống.
import AppKit

func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath { oval(x, y, r, r) }
func oval(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGPath {
  CGPath(ellipseIn: CGRect(x: x - a, y: y - b, width: 2 * a, height: 2 * b), transform: nil)
}
extension CGPath {
  func grow(_ w: CGFloat) -> CGPath {
    union(copy(strokingWithWidth: 2 * w, lineCap: .round, lineJoin: .round, miterLimit: 4))
  }
  func shrink(_ w: CGFloat) -> CGPath {
    subtracting(copy(strokingWithWidth: 2 * w, lineCap: .round, lineJoin: .round, miterLimit: 4))
  }
  func outline(_ w: CGFloat) -> CGPath { subtracting(shrink(w)) }
  func placed(_ s: CGFloat, _ x: CGFloat, _ y: CGFloat) -> CGPath {
    var t = CGAffineTransform(translationX: x, y: y).scaledBy(x: s, y: s).translatedBy(x: -50, y: -50)
    return copy(using: &t)!
  }
}

let line: CGFloat = 6.5
let silhouette = oval(50, 55, 30, 27).union(circle(23, 35, 16)).union(circle(77, 35, 16))
let face = circle(38.5, 51, 3.6).union(circle(61.5, 51, 3.6)).union(oval(50, 61, 6.6, 9.5))
let solid = silhouette.subtracting(face)
/// Đầu nhỏ nằm trong một hình khác: mắt mũi to hơn một chút để còn đọc được.
let small = silhouette.subtracting(circle(38, 50, 5).union(circle(62, 50, 5)).union(oval(50, 62, 8, 11)))
func open(_ w: CGFloat = line) -> CGPath { silhouette.outline(w).union(face) }

func sparkle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
  let p = CGMutablePath(), c = r * 0.16
  p.move(to: CGPoint(x: x, y: y - r))
  for (ex, ey, cx, cy) in [(x + r, y, x + c, y - c), (x, y + r, x + c, y + c), (x - r, y, x - c, y + c), (x, y - r, x - c, y - c)] {
    p.addQuadCurve(to: CGPoint(x: ex, y: ey), control: CGPoint(x: cx, y: cy))
  }
  p.closeSubpath()
  return p.grow(1.2)
}

let bubble: CGPath = {
  let body = CGPath(roundedRect: CGRect(x: 3, y: 9, width: 94, height: 70), cornerWidth: 26, cornerHeight: 26, transform: nil)
  let tail = CGMutablePath()
  tail.move(to: CGPoint(x: 24, y: 66)); tail.addLine(to: CGPoint(x: 24, y: 95)); tail.addLine(to: CGPoint(x: 50, y: 74))
  tail.closeSubpath()
  return body.union(tail.shrink(2).grow(2)).outline(line)
}()

let houseShape: CGPath = {
  let p = CGMutablePath()
  for (i, q) in [(50, 6), (91, 39), (91, 91), (9, 91), (9, 39)].enumerated() {
    let at = CGPoint(x: CGFloat(q.0), y: CGFloat(q.1))
    if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
  }
  p.closeSubpath()
  return p.shrink(8).grow(8)
}()
let house = houseShape.outline(line)

/// Nhà đặc cho tab đang chọn: Koa khoét vào trong.
let homeFill = houseShape.subtracting(small.placed(0.56, 50, 61))

let star = sparkle(84, 17, 17)
let symbols: [(String, CGPath)] = [
  ("koa", open()),
  ("koa.fill", solid),
  ("koa.sparkle", open(line + 0.6).placed(0.9, 44, 57).subtracting(star.grow(6)).union(star)),
  ("koa.bubble", bubble.union(small.placed(0.6, 50, 45))),
  ("koa.house.fill", homeFill),
  ("koa.house", house.union(small.placed(0.56, 50, 61))),
]

/// Every weight and scale is written out (the same drawing, scaled): with only Regular-M in the file, SwiftUI draws
/// nothing at all where it asks for another one, such as the icon of a list row.
///
/// Xuất đủ chín độ đậm × ba cỡ: thiếu cỡ nào thì chỗ xin cỡ ấy (icon đầu hàng trong Cài đặt) trống trơn (01/01/2027).
func svg(_ path: CGPath) -> String {
  func n(_ v: CGFloat) -> String { String(format: "%.3f", v) }
  func data(_ size: CGFloat) -> String {
    var d = ""
    path.applyWithBlock { e in
      let p = e.pointee.points
      // gốc ở đường chân chữ; chữ hoa cao 70,46 nên ô 100 canh giữa quanh -35,23
      func q(_ i: Int) -> String { n((p[i].x - 50) * size) + " " + n((p[i].y - 50) * size - 35.23) }
      switch e.pointee.type {
      case .moveToPoint: d += "M" + q(0)
      case .addLineToPoint: d += "L" + q(0)
      case .addQuadCurveToPoint: d += "Q" + q(0) + " " + q(1)
      case .addCurveToPoint: d += "C" + q(0) + " " + q(1) + " " + q(2)
      case .closeSubpath: d += "Z"
      @unknown default: break
      }
    }
    return d
  }
  let weights = ["Ultralight", "Thin", "Light", "Regular", "Medium", "Semibold", "Bold", "Heavy", "Black"]
  // 1,2: to bằng icon hệ thống đứng cạnh ở thanh tab
  let scales: [(String, CGFloat, CGFloat)] = [("S", 696, 1.2 * 0.79), ("M", 1126, 1.2), ("L", 1556, 1.2 * 1.27)]
  var guides = "", shapes = ""
  for (k, y, size) in scales {
    guides += "      <line id=\"Baseline-\(k)\" x1=\"263\" x2=\"3036\" y1=\"\(y)\" y2=\"\(y)\" style=\"fill:none;stroke:#27AAE1;stroke-width:0.5\"/>\n"
    guides += "      <line id=\"Capline-\(k)\" x1=\"263\" x2=\"3036\" y1=\"\(y - 70.459)\" y2=\"\(y - 70.459)\" style=\"fill:none;stroke:#27AAE1;stroke-width:0.5\"/>\n"
    let d = data(size), half = 50 * size + 5
    for (i, w) in weights.enumerated() {
      let x = 515 + 297 * CGFloat(i)
      for (side, at) in [("left", x - half), ("right", x + half)] {
        guides += "      <line id=\"\(side)-margin-\(w)-\(k)\" x1=\"\(n(at))\" x2=\"\(n(at))\" y1=\"\(y - 96)\" y2=\"\(y + 24)\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5\"/>\n"
      }
      shapes += "      <g id=\"\(w)-\(k)\" transform=\"matrix(1 0 0 1 \(x) \(y))\"><path d=\"\(d)\"/></g>\n"
    }
  }
  return """
  <?xml version="1.0" encoding="UTF-8"?>
  <svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="3300" height="2200">
    <g id="Notes"><text id="template-version" x="3000" y="1933">Template v.3.0</text></g>
    <g id="Guides">
  \(guides)  </g>
    <g id="Symbols">
  \(shapes)  </g>
  </svg>

  """
}

let out = URL(fileURLWithPath: CommandLine.arguments[1]), fm = FileManager.default
try fm.createDirectory(at: out, withIntermediateDirectories: true)
let info = "\"info\" : {\n    \"author\" : \"xcode\",\n    \"version\" : 1\n  }"
try "{\n  \(info)\n}\n".write(to: out.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
for (name, path) in symbols {
  let dir = out.appendingPathComponent("\(name).symbolset")
  try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  try svg(path).write(to: dir.appendingPathComponent("\(name).svg"), atomically: true, encoding: .utf8)
  try "{\n  \(info),\n  \"symbols\" : [\n    {\n      \"filename\" : \"\(name).svg\",\n      \"idiom\" : \"universal\"\n    }\n  ]\n}\n"
    .write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
}

if CommandLine.arguments.count > 2 {
  let w = 240 * symbols.count, h = 330
  let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.setFillColor(.black)
  c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
  for (i, s) in symbols.enumerated() {
    for (size, y) in [(200.0, 20.0), (48, 240), (22, 300)] {
      c.saveGState(); c.translateBy(x: CGFloat(i) * 240 + 20, y: y); c.scaleBy(x: size / 100, y: size / 100)
      c.addPath(s.1); c.fillPath(); c.restoreGState()
    }
  }
  let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
  try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
