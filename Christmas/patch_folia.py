# 圣诞树合体版补丁：播放页叠加特效 + 底部 tree.fill 开关（12/20–26 默认开）。
# 布局（网易云式，锚点已对 1.9.5 真实 FoliaUI 核实）：
# - 树插在 ZStack 里封面/歌词页之前（垫底）；封面页开树时把大封面
#   opacity 置 0（保留布局占位），树占原封面位置成主视觉，歌名歌手在树下；
# - 歌词页传 dimmed，整树 0.35 透明度垫在歌词后面，不重叠抢字。
# 只传已确认存在的 player.isPlaying 和 page；封面变色入口 coverHue 在
# ChristmasTreeOverlay 里已预留，等确认 FoliaUI 的封面颜色状态名后再传，
# 现在不猜属性名，避免 1.9.5 编译失败。未传时 6 套主题定时轮换。
import pathlib, sys
p = pathlib.Path("Sources/FoliaUI.swift")
s = p.read_text()
def rep(old, new):
    global s
    assert old in s, f"not found: {old[:60]}"
    s = s.replace(old, new, 1)
rep("    @State private var showDeleteConfirm = false",
    "    @State private var showDeleteConfirm = false\n"
    "    @State private var showChristmasTree = ChristmasTreeOverlay.isSeason")
rep("""            if page == .cover {""",
    """            if showChristmasTree {
                ChristmasTreeOverlay(playing: player.isPlaying,
                                     dimmed: page == .lyrics)
            }

            if page == .cover {""")
# 开树时隐藏大封面（opacity 0 保留占位和点按切歌词的手势区），
# 树从后面露出来占封面位置；关树恢复封面。
rep("""                coverArtwork(side: side)
                    .padding(.horizontal, 38)""",
    """                coverArtwork(side: side)
                    .padding(.horizontal, 38)
                    .opacity(showChristmasTree ? 0 : 1)
                    .animation(.easeInOut(duration: 0.25), value: showChristmasTree)""")
rep("""            deleteSongButton
            Spacer(minLength: 0)""",
    """            deleteSongButton
            Spacer(minLength: 0)
            bottomIconButton(icon: "tree.fill", active: showChristmasTree) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.easeInOut(duration: 0.25)) {
                    showChristmasTree.toggle()
                }
            }
            .accessibilityLabel(showChristmasTree ? "关闭圣诞树特效" : "打开圣诞树特效")
            Spacer(minLength: 0)""")
p.write_text(s)
print("patched FoliaUI.swift")
