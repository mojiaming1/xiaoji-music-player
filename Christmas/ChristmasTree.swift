import SwiftUI

/// 圣诞树特效（基于 1.9.5 重做，网易云 + QQ 音乐合体版）：
/// 6 种整树配色主题平滑过渡 + 螺旋灯串 + 树下礼物盒 + 发光音符树顶
/// + 飘雪 + 主题色烟花。纯 Canvas + TimelineView，无第三方依赖，iOS 16 可用。
/// 播放时转得快、烟花密、换色勤；暂停时放慢，不抢歌词和封面。
///
/// 主题选择：
/// - 传入 coverHue（封面主色色相 0...1）时，按色相就近选一套主题并固定，
///   切歌换封面即换色（网易云式）。
/// - 未传入时，6 套主题定时轮换、平滑过渡（当前补丁走这条：
///   1.9.5 FoliaUI 里没有可确认的封面颜色状态，先不猜属性名以免编译失败；
///   以后确认了封面状态，把色相传进来即可切换到封面变色）。
struct ChristmasTreeOverlay: View {
    var playing: Bool
    var coverHue: Double? = nil
    /// 歌词页传 true：整树降到 0.35 透明度垫在歌词后面，不抢字；
    /// 封面页传 false：树是主视觉（大封面由补丁隐藏，标题在树下）。
    var dimmed: Bool = false

    /// 12 月 20–26 日默认开启，其余时间靠播放页底部按钮手动开。
    static var isSeason: Bool {
        let c = Calendar.current.dateComponents([.month, .day], from: Date())
        return c.month == 12 && (20...26).contains(c.day ?? 0)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let theme = currentTheme(at: t)
                drawSnow(&context, size: size, t: t)
                drawTree(&context, size: size, t: t, theme: theme)
                drawGarland(&context, size: size, t: t, theme: theme)
                drawGifts(&context, size: size, t: t, theme: theme)
                drawTopper(&context, size: size, t: t, theme: theme)
                drawFireworks(&context, size: size, t: t, theme: theme)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .opacity(dimmed ? 0.35 : 1.0)
        .animation(.easeInOut(duration: 0.25), value: dimmed)
    }

    // MARK: - 主题

    private struct RGB {
        var r: Double, g: Double, b: Double
        func color(_ alpha: Double = 1) -> Color {
            Color(red: r, green: g, blue: b).opacity(alpha)
        }
        static func lerp(_ a: RGB, _ b: RGB, _ f: Double) -> RGB {
            RGB(r: a.r + (b.r - a.r) * f,
                g: a.g + (b.g - a.g) * f,
                b: a.b + (b.b - a.b) * f)
        }
    }

    private struct Theme {
        var primary: RGB    // 树身主色
        var secondary: RGB  // 树身辅色（粒子间混色）
        var accent: RGB     // 装饰球 / 烟花点缀
        var garland: RGB    // 螺旋灯串
        var glow: RGB       // 树身光晕
    }

    /// 6 套主题：经典绿 / 蓝紫 / 白银 / 橙红金 / 粉品红 / 青绿。
    private static let themes: [Theme] = [
        Theme(primary: RGB(r: 0.25, g: 0.95, b: 0.45),
              secondary: RGB(r: 0.10, g: 0.65, b: 0.30),
              accent: RGB(r: 1.00, g: 0.30, b: 0.30),
              garland: RGB(r: 1.00, g: 0.90, b: 0.55),
              glow: RGB(r: 0.20, g: 0.90, b: 0.40)),
        Theme(primary: RGB(r: 0.45, g: 0.50, b: 1.00),
              secondary: RGB(r: 0.65, g: 0.35, b: 1.00),
              accent: RGB(r: 0.55, g: 0.90, b: 1.00),
              garland: RGB(r: 0.90, g: 0.92, b: 1.00),
              glow: RGB(r: 0.45, g: 0.45, b: 1.00)),
        Theme(primary: RGB(r: 0.95, g: 0.97, b: 1.00),
              secondary: RGB(r: 0.70, g: 0.78, b: 0.90),
              accent: RGB(r: 1.00, g: 0.85, b: 0.40),
              garland: RGB(r: 1.00, g: 0.95, b: 0.75),
              glow: RGB(r: 0.85, g: 0.90, b: 1.00)),
        Theme(primary: RGB(r: 1.00, g: 0.45, b: 0.20),
              secondary: RGB(r: 1.00, g: 0.70, b: 0.25),
              accent: RGB(r: 1.00, g: 0.85, b: 0.30),
              garland: RGB(r: 1.00, g: 0.92, b: 0.60),
              glow: RGB(r: 1.00, g: 0.50, b: 0.20)),
        Theme(primary: RGB(r: 1.00, g: 0.40, b: 0.75),
              secondary: RGB(r: 0.90, g: 0.25, b: 0.95),
              accent: RGB(r: 1.00, g: 0.75, b: 0.90),
              garland: RGB(r: 1.00, g: 0.90, b: 0.95),
              glow: RGB(r: 1.00, g: 0.40, b: 0.80)),
        Theme(primary: RGB(r: 0.20, g: 0.95, b: 0.80),
              secondary: RGB(r: 0.15, g: 0.75, b: 0.55),
              accent: RGB(r: 0.60, g: 1.00, b: 0.90),
              garland: RGB(r: 0.90, g: 1.00, b: 0.95),
              glow: RGB(r: 0.20, g: 0.95, b: 0.75)),
    ]

    /// 封面色相 → 主题下标（白银无对应色相，只在轮换里出现）。
    private func themeIndex(forHue hue: Double) -> Int {
        switch hue {
        case 0.03..<0.14: return 3   // 橙红金
        case 0.14..<0.38: return 0   // 经典绿
        case 0.38..<0.55: return 5   // 青绿
        case 0.55..<0.83: return 1   // 蓝紫
        default: return 4            // 粉品红（含红色端）
        }
    }

    private func currentTheme(at t: Double) -> Theme {
        if let hue = coverHue {
            return Self.themes[themeIndex(forHue: hue)]
        }
        // 定时轮换：播放时每 20 秒一套，暂停时 36 秒；最后 2.5 秒平滑过渡到下一套。
        let period = playing ? 20.0 : 36.0
        let cycle = t / period
        let index = Int(cycle.rounded(.down)) % Self.themes.count
        let phase = cycle - Double(Int(cycle.rounded(.down)))
        let fadeStart = 1.0 - 2.5 / period
        guard phase > fadeStart else { return Self.themes[index] }
        var f = (phase - fadeStart) / (1.0 - fadeStart)
        f = f * f * (3 - 2 * f)  // smoothstep
        let a = Self.themes[index]
        let b = Self.themes[(index + 1) % Self.themes.count]
        return Theme(primary: RGB.lerp(a.primary, b.primary, f),
                     secondary: RGB.lerp(a.secondary, b.secondary, f),
                     accent: RGB.lerp(a.accent, b.accent, f),
                     garland: RGB.lerp(a.garland, b.garland, f),
                     glow: RGB.lerp(a.glow, b.glow, f))
    }

    // MARK: - 几何（树身范围，三处共用）

    private func treeGeometry(_ size: CGSize)
        -> (cx: Double, topY: Double, bottomY: Double, maxR: Double) {
        // 树身收在屏幕上半部（8%–45%），正好占原大封面的位置，
        // 礼物盒在树下、歌名歌手再往下，互不重叠（网易云式布局）。
        (size.width / 2, size.height * 0.08, size.height * 0.45,
         min(size.width * 0.36, 170.0))
    }

    // 确定性伪随机：同一颗粒子每帧位置一致，不闪烁。
    private func rand(_ seed: Int) -> Double {
        var x = UInt64(bitPattern: Int64(seed &* 2654435761 &+ 1013904223))
        x ^= x >> 13; x &*= 0x5bd1e995; x ^= x >> 15
        return Double(x % 100000) / 100000.0
    }

    // MARK: - 飘雪

    private func drawSnow(_ ctx: inout GraphicsContext, size: CGSize, t: Double) {
        for i in 0..<90 {
            let speed = 14.0 + rand(i) * 26.0
            let x0 = rand(i + 1000) * size.width
            let drift = sin(t * 0.7 + rand(i + 2000) * 6.28) * 14.0
            let y = (rand(i + 3000) * size.height + t * speed)
                .truncatingRemainder(dividingBy: size.height + 20) - 10
            let r = 1.0 + rand(i + 4000) * 2.2
            let rect = CGRect(x: x0 + drift, y: y, width: r * 2, height: r * 2)
            ctx.fill(Path(ellipseIn: rect),
                     with: .color(.white.opacity(0.25 + rand(i + 5000) * 0.55)))
        }
    }

    // MARK: - 粒子树身

    private func drawTree(_ ctx: inout GraphicsContext, size: CGSize,
                          t: Double, theme: Theme) {
        let (cx, topY, bottomY, maxR) = treeGeometry(size)
        let spin = t * (playing ? 0.55 : 0.22)

        // 树身光晕（随主题变色）
        let glowRect = CGRect(x: cx - maxR * 1.25, y: topY - 30,
                              width: maxR * 2.5, height: (bottomY - topY) + 90)
        ctx.fill(Path(ellipseIn: glowRect),
                 with: .radialGradient(Gradient(colors: [
                    theme.glow.color(0.16), .clear]),
                    center: CGPoint(x: cx, y: (topY + bottomY) / 2),
                    startRadius: 10, endRadius: maxR * 1.4))

        // 螺旋粒子：高度越高半径越小，绕轴旋转，背面粒子变暗变小。
        // 主/辅色按粒子混排，少量装饰球用主题点缀色。
        let count = 520
        for i in 0..<count {
            let f = Double(i) / Double(count)              // 0 顶 → 1 底
            let y = topY + f * (bottomY - topY)
            let radius = maxR * pow(f, 0.82)
            let theta = f * 22.0 + spin + rand(i + 7000) * 0.35
            let depth = cos(theta)                          // 1 正面 / -1 背面
            let x = cx + sin(theta) * radius
            let front = (depth + 1) / 2
            let isOrnament = i % 17 == 0 || i % 17 == 9
            let r = (1.1 + front * 2.4 + rand(i + 8000) * 1.2)
                * (isOrnament ? 1.5 : 1.0)
            let twinkle = 0.72 + 0.28 * sin(t * 3.0 + rand(i + 9000) * 6.28)
            let base = isOrnament ? theme.accent
                : (i % 3 == 0 ? theme.secondary : theme.primary)
            let alpha = (0.18 + front * 0.82) * twinkle
            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            ctx.fill(Path(ellipseIn: rect), with: .color(base.color(alpha)))
            if front > 0.92 {
                // 正面亮点加一层小光晕，像灯串反光。
                let halo = rect.insetBy(dx: -r * 1.6, dy: -r * 1.6)
                ctx.fill(Path(ellipseIn: halo),
                         with: .color(base.color(0.10 * twinkle)))
            }
        }

        // 树干
        let trunk = CGRect(x: cx - 7, y: bottomY + 4, width: 14, height: 26)
        ctx.fill(Path(roundedRect: trunk, cornerRadius: 4),
                 with: .color(Color(red: 0.45, green: 0.28, blue: 0.16).opacity(0.9)))
    }

    // MARK: - 螺旋灯串（QQ 音乐式）

    private func drawGarland(_ ctx: inout GraphicsContext, size: CGSize,
                             t: Double, theme: Theme) {
        let (cx, topY, bottomY, maxR) = treeGeometry(size)
        let spin = t * (playing ? 0.55 : 0.22)
        // 一条绕树螺旋线，只画正面半圈，背面断开，营造缠绕感；
        // 沿线每隔一段放一颗亮灯珠，呼吸闪烁。
        var path = Path()
        var penDown = false
        let steps = 220
        for s in 0...steps {
            let f = Double(s) / Double(steps)
            let y = topY + 6 + f * (bottomY - topY - 10)
            let radius = maxR * pow(f, 0.82) * 1.02
            let theta = f * 22.0 + spin + 0.9
            let depth = cos(theta)
            let p = CGPoint(x: cx + sin(theta) * radius, y: y)
            if depth > -0.15 {
                if penDown { path.addLine(to: p) } else { path.move(to: p) }
                penDown = true
            } else {
                penDown = false
            }
            if s % 11 == 0 && depth > 0.1 {
                let tw = 0.65 + 0.35 * sin(t * 4.0 + Double(s))
                let r = 2.0 + depth * 1.6
                let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect.insetBy(dx: -r, dy: -r)),
                         with: .color(theme.garland.color(0.16 * tw)))
                ctx.fill(Path(ellipseIn: rect),
                         with: .color(theme.garland.color(0.95 * tw)))
            }
        }
        ctx.stroke(path, with: .color(theme.garland.color(0.55)),
                   style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    // MARK: - 树下礼物盒（QQ 音乐式）

    private func drawGifts(_ ctx: inout GraphicsContext, size: CGSize,
                           t: Double, theme: Theme) {
        let (cx, _, bottomY, maxR) = treeGeometry(size)
        let baseY = bottomY + 30
        // 三个盒子：位置/大小/颜色固定，丝带用主题点缀色，轻微呼吸浮动。
        let boxes: [(dx: Double, w: Double, h: Double, body: RGB)] = [
            (-maxR * 0.55, 44, 34, RGB(r: 0.85, g: 0.25, b: 0.30)),
            (maxR * 0.08, 54, 42, theme.primary),
            (maxR * 0.62, 38, 30, RGB(r: 0.25, g: 0.45, b: 0.90)),
        ]
        for (i, box) in boxes.enumerated() {
            let bob = sin(t * 1.6 + Double(i) * 2.1) * (playing ? 2.0 : 0.8)
            let rect = CGRect(x: cx + box.dx - box.w / 2,
                              y: baseY - box.h + bob,
                              width: box.w, height: box.h)
            // 盒身
            ctx.fill(Path(roundedRect: rect, cornerRadius: 4),
                     with: .color(box.body.color(0.92)))
            // 盒盖
            let lid = CGRect(x: rect.minX - 3, y: rect.minY - 7,
                             width: box.w + 6, height: 10)
            ctx.fill(Path(roundedRect: lid, cornerRadius: 3),
                     with: .color(box.body.color(1.0)))
            // 丝带（竖条 + 盖上横条）
            let ribbon = theme.garland
            let vStrip = CGRect(x: rect.midX - 3.5, y: lid.minY,
                                width: 7, height: rect.maxY - lid.minY)
            ctx.fill(Path(vStrip), with: .color(ribbon.color(0.95)))
            // 蝴蝶结：两个小椭圆
            for side in [-1.0, 1.0] {
                let bow = CGRect(x: rect.midX + side * 9 - 7,
                                 y: lid.minY - 8, width: 14, height: 8)
                ctx.fill(Path(ellipseIn: bow),
                         with: .color(ribbon.color(0.95)))
            }
        }
    }

    // MARK: - 音符树顶（QQ 音乐式）+ 小星星陪衬

    private func drawTopper(_ ctx: inout GraphicsContext, size: CGSize,
                            t: Double, theme: Theme) {
        let (cx, topY, _, _) = treeGeometry(size)
        let gold = RGB(r: 1.0, g: 0.85, b: 0.30)
        let pulse = 0.85 + 0.15 * sin(t * 2.4)
        let cy = topY - 26

        // 光晕
        let haloR = 34.0 * pulse
        let halo = CGRect(x: cx - haloR, y: cy - haloR,
                          width: haloR * 2, height: haloR * 2)
        ctx.fill(Path(ellipseIn: halo),
                 with: .radialGradient(Gradient(colors: [
                    theme.garland.color(0.35), .clear]),
                    center: CGPoint(x: cx, y: cy),
                    startRadius: 2, endRadius: haloR))

        // 双八分音符：两个符头 + 两根符干 + 一道横梁，整体微摆。
        let sway = sin(t * 1.8) * (playing ? 3.0 : 1.2)
        let headY = cy + 12
        let leftHead = CGPoint(x: cx - 11 + sway, y: headY)
        let rightHead = CGPoint(x: cx + 13 + sway, y: headY - 4)
        for head in [leftHead, rightHead] {
            let rect = CGRect(x: head.x - 7, y: head.y - 5, width: 14, height: 10)
            ctx.fill(Path(ellipseIn: rect), with: .color(gold.color(pulse)))
        }
        var stems = Path()
        stems.move(to: CGPoint(x: leftHead.x + 6, y: leftHead.y - 2))
        stems.addLine(to: CGPoint(x: leftHead.x + 6, y: headY - 26))
        stems.move(to: CGPoint(x: rightHead.x + 6, y: rightHead.y - 2))
        stems.addLine(to: CGPoint(x: rightHead.x + 6, y: headY - 30))
        ctx.stroke(stems, with: .color(gold.color(pulse)),
                   style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
        var beam = Path()
        beam.move(to: CGPoint(x: leftHead.x + 4.5, y: headY - 27.5))
        beam.addLine(to: CGPoint(x: rightHead.x + 7.5, y: headY - 31.5))
        beam.addLine(to: CGPoint(x: rightHead.x + 7.5, y: headY - 24.5))
        beam.addLine(to: CGPoint(x: leftHead.x + 4.5, y: headY - 20.5))
        beam.closeSubpath()
        ctx.fill(beam, with: .color(gold.color(pulse)))

        // 右上小星星陪衬，呼吸缩放。
        let starC = CGPoint(x: cx + 30 + sway, y: cy - 18)
        let starR = 7.0 + sin(t * 2.4) * 1.2
        var star = Path()
        for k in 0..<10 {
            let angle = -Double.pi / 2 + Double(k) * Double.pi / 5
            let rr = k % 2 == 0 ? starR : starR * 0.45
            let p = CGPoint(x: starC.x + cos(angle) * rr,
                            y: starC.y + sin(angle) * rr)
            if k == 0 { star.move(to: p) } else { star.addLine(to: p) }
        }
        star.closeSubpath()
        ctx.fill(star, with: .color(gold.color(0.9 * pulse)))
    }

    // MARK: - 烟花（网易云式放炮，颜色跟主题）

    private func drawFireworks(_ ctx: inout GraphicsContext, size: CGSize,
                               t: Double, theme: Theme) {
        // 每 2.8 秒一轮（暂停时 4.5 秒），三处错峰炸开，粒子带重力下坠并淡出。
        let cycle = playing ? 2.8 : 4.5
        let palette: [RGB] = [theme.accent, theme.primary,
                              theme.garland, theme.secondary]
        for burst in 0..<3 {
            let local = (t / cycle + Double(burst) / 3.0)
            let phase = local.truncatingRemainder(dividingBy: 1.0)
            let round = Int(local.rounded(.down))
            let cx = size.width * (0.18 + 0.64 * rand(burst * 131 + round * 17))
            let cy = size.height * (0.14 + 0.22 * rand(burst * 197 + round * 29))
            let base = palette[(burst + round) % palette.count]
            let age = phase * cycle
            guard age < 1.6 else { continue }
            let fade = max(0.0, 1.0 - age / 1.6)
            for i in 0..<42 {
                let angle = Double(i) / 42.0 * 2 * Double.pi + rand(i + burst) * 0.15
                let v = 46.0 + rand(i + 500 + burst) * 58.0
                let x = cx + cos(angle) * v * age
                let y = cy + sin(angle) * v * age + 34.0 * age * age
                let r = 1.6 * fade + 0.4
                let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect),
                         with: .color(base.color(0.85 * fade)))
            }
        }
    }
}
