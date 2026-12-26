import SwiftUI

/// 圣诞树特效（1.9.5，烟花粒子版，自研实现，未使用任何第三方素材）：
/// ~2600 颗发光粒子按分层树冠轮廓排布（中心密、边缘垂枝），加色混合
/// 叠出辉光；自下而上的亮波周期扫过整树，像烟花重新点亮树形；
/// 树周有主题色烟花绽放、星空背景、树顶星呼吸。6 套整树配色主题
/// 平滑轮换（或按 coverHue 固定）。纯 Canvas + TimelineView，iOS 16。
///
/// 布局（补丁侧，a592c5a）：封面页开树时大封面隐藏，树占封面位置
/// 成主视觉、歌名歌手在树下；歌词页 dimmed 整树 0.35 透明度垫底。
///
/// 溢出安全：时间先对一周取余再参与运算，随机种子只用小整数取余，
/// 不对大时间戳做 Int 乘法（此前闪退的根因，cf2129b）。
struct ChristmasTreeOverlay: View {
    var playing: Bool
    var coverHue: Double? = nil
    /// 歌词页传 true：整树降到 0.35 透明度垫在歌词后面，不抢字。
    var dimmed: Bool = false

    /// 12 月 20–26 日默认开启，其余时间靠播放页底部按钮手动开。
    static var isSeason: Bool {
        let c = Calendar.current.dateComponents([.month, .day], from: Date())
        return c.month == 12 && (20...26).contains(c.day ?? 0)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { context, size in
                // 时间对一周取余：sin/周期运算数值始终温和，不溢出。
                let t = timeline.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: 604_800)
                let theme = currentTheme(at: t)
                var ctx = context
                ctx.blendMode = .plusLighter   // 加色混合 = 发光感
                drawStars(&ctx, size: size, t: t)
                drawTree(&ctx, size: size, t: t, theme: theme)
                drawTopper(&ctx, size: size, t: t, theme: theme)
                drawFireworks(&ctx, size: size, t: t, theme: theme)
                drawSnow(&ctx, size: size, t: t)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .opacity(dimmed ? 0.35 : 1.0)
        .animation(.easeInOut(duration: 0.25), value: dimmed)
    }

    // MARK: - 主题（6 套整树配色）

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
        var primary: RGB
        var secondary: RGB
        var accent: RGB
        var spark: RGB   // 火花/灯珠色
    }

    private static let themes: [Theme] = [
        Theme(primary: RGB(r: 0.25, g: 0.95, b: 0.45),   // 经典绿
              secondary: RGB(r: 0.10, g: 0.65, b: 0.30),
              accent: RGB(r: 1.00, g: 0.30, b: 0.30),
              spark: RGB(r: 1.00, g: 0.90, b: 0.55)),
        Theme(primary: RGB(r: 0.45, g: 0.50, b: 1.00),   // 蓝紫
              secondary: RGB(r: 0.65, g: 0.35, b: 1.00),
              accent: RGB(r: 0.55, g: 0.90, b: 1.00),
              spark: RGB(r: 0.90, g: 0.92, b: 1.00)),
        Theme(primary: RGB(r: 0.95, g: 0.97, b: 1.00),   // 白银
              secondary: RGB(r: 0.70, g: 0.78, b: 0.90),
              accent: RGB(r: 1.00, g: 0.85, b: 0.40),
              spark: RGB(r: 1.00, g: 0.95, b: 0.75)),
        Theme(primary: RGB(r: 1.00, g: 0.45, b: 0.20),   // 橙红金
              secondary: RGB(r: 1.00, g: 0.70, b: 0.25),
              accent: RGB(r: 1.00, g: 0.85, b: 0.30),
              spark: RGB(r: 1.00, g: 0.92, b: 0.60)),
        Theme(primary: RGB(r: 1.00, g: 0.40, b: 0.75),   // 粉品红
              secondary: RGB(r: 0.90, g: 0.25, b: 0.95),
              accent: RGB(r: 1.00, g: 0.75, b: 0.90),
              spark: RGB(r: 1.00, g: 0.90, b: 0.95)),
        Theme(primary: RGB(r: 0.20, g: 0.95, b: 0.80),   // 青绿
              secondary: RGB(r: 0.15, g: 0.75, b: 0.55),
              accent: RGB(r: 0.60, g: 1.00, b: 0.90),
              spark: RGB(r: 0.90, g: 1.00, b: 0.95)),
    ]

    private func themeIndex(forHue hue: Double) -> Int {
        switch hue {
        case 0.03..<0.14: return 3
        case 0.14..<0.38: return 0
        case 0.38..<0.55: return 5
        case 0.55..<0.83: return 1
        default: return 4
        }
    }

    private func currentTheme(at t: Double) -> Theme {
        if let hue = coverHue {
            return Self.themes[themeIndex(forHue: hue)]
        }
        // 定时轮换：播放 20 秒一套，暂停 36 秒；末尾 2.5 秒平滑过渡。
        let period = playing ? 20.0 : 36.0
        let cycle = t / period
        let whole = cycle.rounded(.down)
        let index = Int(whole.truncatingRemainder(
            dividingBy: Double(Self.themes.count)))
        let phase = cycle - whole
        let fadeStart = 1.0 - 2.5 / period
        guard phase > fadeStart else { return Self.themes[index] }
        var f = (phase - fadeStart) / (1.0 - fadeStart)
        f = f * f * (3 - 2 * f)
        let a = Self.themes[index]
        let b = Self.themes[(index + 1) % Self.themes.count]
        return Theme(primary: RGB.lerp(a.primary, b.primary, f),
                     secondary: RGB.lerp(a.secondary, b.secondary, f),
                     accent: RGB.lerp(a.accent, b.accent, f),
                     spark: RGB.lerp(a.spark, b.spark, f))
    }

    // MARK: - 几何与粒子表（预计算一次）

    private func treeGeometry(_ size: CGSize)
        -> (cx: Double, topY: Double, bottomY: Double, maxR: Double) {
        // 树身占屏幕 7.5%–47%，正好是原大封面的位置，标题在其下。
        (size.width / 2, size.height * 0.075, size.height * 0.47,
         min(size.width * 0.40, 175.0))
    }

    private struct Particle {
        var f: Double      // 0 顶 → 1 底
        var x: Double      // -1...1 相对半宽
        var phase: Double
        var size: Double
        var cls: Int       // 0-4 主/辅混色档，5 点缀，6 火花
        var tw: Double
    }

    /// ~2600 颗：底部更密（sqrt 分布）、中心密（三角分布）、
    /// 16% 边缘火花。确定性生成，每帧位置只随时间微动。
    private static let particles: [Particle] = {
        var state: UInt64 = 0x9E3779B97F4A7C15
        func next() -> Double {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Double(state % 100_000) / 100_000.0
        }
        return (0..<2600).map { _ in
            let f = sqrt(next())
            var x = next() + next() - 1
            if next() < 0.16 {
                x = (x < 0 ? -1.0 : 1.0) * (0.72 + next() * 0.28)
            }
            let roll = next()
            let cls = roll < 0.06 ? 5 : (roll < 0.15 ? 6
                        : min(4, Int(next() * 5)))
            return Particle(f: f, x: x, phase: next() * 6.283,
                            size: 0.6 + next() * 1.5, cls: cls,
                            tw: 0.6 + next() * 2.2)
        }
    }()

    /// 小种子确定性伪随机（种子先取余，绝不溢出）。
    private func rand(_ seed: Int) -> Double {
        var x = UInt64(bitPattern: Int64(
            (seed % 100_000) &* 2654435761 &+ 1013904223))
        x ^= x >> 13; x &*= 0x5bd1e995; x ^= x >> 15
        return Double(x % 100_000) / 100_000.0
    }

    // MARK: - 星空

    private func drawStars(_ ctx: inout GraphicsContext,
                           size: CGSize, t: Double) {
        var buckets = [Path](repeating: Path(), count: 3)
        for i in 0..<170 {
            let x = rand(i * 3 + 11) * size.width
            let y = rand(i * 3 + 12) * size.height * 0.75
            let r = 0.4 + rand(i * 3 + 13) * 1.3
            let a = abs(sin(t * 0.9 + rand(i + 77) * 6.283))
            let level = min(2, Int(a * 3))
            buckets[level].addEllipse(in: CGRect(
                x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        for (level, path) in buckets.enumerated() {
            ctx.fill(path, with: .color(
                .white.opacity(0.18 + Double(level) * 0.24)))
        }
    }

    // MARK: - 烟花粒子树身

    private func drawTree(_ ctx: inout GraphicsContext, size: CGSize,
                          t: Double, theme: Theme) {
        let (cx, topY, bottomY, maxR) = treeGeometry(size)

        // 树身大光晕
        let glowRect = CGRect(x: cx - maxR * 1.3, y: topY - 40,
                              width: maxR * 2.6,
                              height: (bottomY - topY) + 110)
        ctx.fill(Path(ellipseIn: glowRect),
                 with: .radialGradient(Gradient(colors: [
                    theme.primary.color(0.20), .clear]),
                    center: CGPoint(x: cx, y: (topY + bottomY) / 2),
                    startRadius: 10, endRadius: maxR * 1.45))

        // 7 种颜色档 × 5 档透明度分桶合并填充：2600 颗只填 35 次。
        let colors: [RGB] = (0...4).map {
            RGB.lerp(theme.primary, theme.secondary, Double($0) / 4)
        } + [theme.accent, theme.spark]
        var core = [Path](repeating: Path(), count: 7 * 5)
        var halo = [Path](repeating: Path(), count: 7)

        // 自下而上的亮波：周期扫过整树，像烟花重新点亮树形。
        let wavePeriod = playing ? 4.0 : 7.0
        let wave = 1 - t.truncatingRemainder(dividingBy: wavePeriod)
            / wavePeriod
        let swaySpeed = playing ? 0.9 : 0.4

        for (i, p) in Self.particles.enumerated() {
            let tier = 1 - 0.07 * sin(p.f * Double.pi * 7)
            let half = maxR * (0.05 + 0.95 * pow(p.f, 0.85)) * tier
            let x = cx + p.x * half
                + sin(t * swaySpeed + p.phase) * (1 + p.f * 3)
            let y = topY + p.f * (bottomY - topY)
                + pow(abs(p.x), 1.6) * size.height * 0.028 * p.f
                + sin(t * 1.3 + p.phase * 2) * 1.2
            let twinkle = 0.55 + 0.45 * sin(t * p.tw * 2.4 + p.phase * 3)
            let d = p.f - wave
            let boost = exp(-d * d / 0.008) * 0.9
            let alpha = min(1, (0.28 + 0.62 * twinkle)
                            * (1 - abs(p.x) * 0.35) + boost)
            let r = p.size * (1 + boost * 0.7)
            let level = min(4, Int(alpha * 5))
            core[p.cls * 5 + level].addEllipse(in: CGRect(
                x: x - r, y: y - r, width: r * 2, height: r * 2))
            if i % 4 == 0 {   // 四分之一粒子带大光晕，叠出辉光
                let hr = p.size * 3.2
                halo[p.cls].addEllipse(in: CGRect(
                    x: x - hr, y: y - hr, width: hr * 2, height: hr * 2))
            }
        }
        for cls in 0..<7 {
            ctx.fill(halo[cls], with: .color(colors[cls].color(0.10)))
        }
        for cls in 0..<7 {
            for level in 0..<5 {
                let alpha = 0.14 + Double(level) * 0.21
                ctx.fill(core[cls * 5 + level],
                         with: .color(colors[cls].color(alpha)))
            }
        }

        // 地面光晕（树下反射）
        let ground = CGRect(x: cx - maxR * 1.15, y: bottomY + 6,
                            width: maxR * 2.3, height: 40)
        ctx.fill(Path(ellipseIn: ground),
                 with: .radialGradient(Gradient(colors: [
                    theme.primary.color(0.32), .clear]),
                    center: CGPoint(x: cx, y: bottomY + 26),
                    startRadius: 4, endRadius: maxR * 1.15))
    }

    // MARK: - 树顶星

    private func drawTopper(_ ctx: inout GraphicsContext, size: CGSize,
                            t: Double, theme: Theme) {
        let (cx, topY, _, _) = treeGeometry(size)
        let cy = topY - 16
        let pulse = 0.85 + 0.15 * sin(t * 2.4)
        let gold = RGB(r: 1.0, g: 0.85, b: 0.35)

        let haloR = 36.0 * pulse
        ctx.fill(Path(ellipseIn: CGRect(x: cx - haloR, y: cy - haloR,
                                        width: haloR * 2,
                                        height: haloR * 2)),
                 with: .radialGradient(Gradient(colors: [
                    theme.spark.color(0.38), .clear]),
                    center: CGPoint(x: cx, y: cy),
                    startRadius: 2, endRadius: haloR))

        // 四向光芒，缓慢旋转
        var rays = Path()
        for k in 0..<4 {
            let a = Double(k) * Double.pi / 4 + t * 0.15
            let r = 20.0 * pulse
            rays.move(to: CGPoint(x: cx - cos(a) * r, y: cy - sin(a) * r))
            rays.addLine(to: CGPoint(x: cx + cos(a) * r,
                                     y: cy + sin(a) * r))
        }
        ctx.stroke(rays, with: .color(gold.color(0.5 * pulse)),
                   style: StrokeStyle(lineWidth: 2, lineCap: .round))

        // 五角星本体，呼吸缩放
        let starR = 9.0 * pulse
        var star = Path()
        for k in 0..<10 {
            let angle = -Double.pi / 2 + Double(k) * Double.pi / 5
            let rr = k % 2 == 0 ? starR : starR * 0.45
            let p = CGPoint(x: cx + cos(angle) * rr,
                            y: cy + sin(angle) * rr)
            if k == 0 { star.move(to: p) } else { star.addLine(to: p) }
        }
        star.closeSubpath()
        ctx.fill(star, with: .color(gold.color(pulse)))
    }

    // MARK: - 烟花放炮（树周绽放，带拖尾）

    private func drawFireworks(_ ctx: inout GraphicsContext,
                               size: CGSize, t: Double, theme: Theme) {
        let cycle = playing ? 1.4 : 2.6
        let palette: [RGB] = [theme.accent, theme.primary,
                              theme.spark, theme.secondary]
        for burst in 0..<3 {
            let local = t / cycle + Double(burst) / 3.0
            let whole = local.rounded(.down)
            let phase = local - whole
            // 轮次只取余后做种子，数值恒小，不溢出。
            let round = Int(whole.truncatingRemainder(dividingBy: 10_000))
            let age = phase * cycle
            guard age < 1.25 else { continue }
            let fade = max(0, 1 - age / 1.25)
            let bx = size.width * (0.22 + 0.56 * rand(burst * 131 + round * 17))
            let by = size.height * (0.10 + 0.24 * rand(burst * 197 + round * 29))
            let base = palette[(burst + round) % palette.count]
            var trails = Path()
            var heads = Path()
            for i in 0..<70 {
                let angle = Double(i) / 70 * 2 * Double.pi
                    + rand(i + burst * 7) * 0.15
                let v = 30 + rand(i + 500 + burst) * 95
                let drag = 1 - exp(-age * 1.8)   // 空气阻力感
                let x = bx + cos(angle) * v * drag / 1.8
                let y = by + (sin(angle) * v - 18) * drag / 1.8
                    + 27 * age * age              // 重力下坠
                let tx = x - cos(angle) * v * 0.035 * fade
                let ty = y - sin(angle) * v * 0.035 * fade
                trails.move(to: CGPoint(x: tx, y: ty))
                trails.addLine(to: CGPoint(x: x, y: y))
                heads.addEllipse(in: CGRect(x: x - 1.3, y: y - 1.3,
                                            width: 2.6, height: 2.6))
            }
            ctx.stroke(trails, with: .color(base.color(0.75 * fade)),
                       style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            ctx.fill(heads, with: .color(.white.opacity(0.8 * fade)))
        }
    }

    // MARK: - 飘雪（轻量）

    private func drawSnow(_ ctx: inout GraphicsContext,
                          size: CGSize, t: Double) {
        var path = Path()
        for i in 0..<55 {
            let speed = 12.0 + rand(i + 1000) * 22.0
            let x = rand(i + 2000) * size.width
                + sin(t * 0.7 + rand(i + 3000) * 6.283) * 12
            let y = (rand(i + 4000) * size.height + t * speed)
                .truncatingRemainder(dividingBy: size.height + 20) - 10
            let r = 0.8 + rand(i + 5000) * 1.8
            path.addEllipse(in: CGRect(x: x - r, y: y - r,
                                       width: r * 2, height: r * 2))
        }
        ctx.fill(path, with: .color(.white.opacity(0.5)))
    }
}
