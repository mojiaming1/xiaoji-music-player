# 圣诞树合体版补丁：播放页叠加特效 + 底部 tree.fill 开关（12/20–26 默认开）。
# 只传已确认存在的 player.isPlaying；封面变色入口 coverHue 在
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
                ChristmasTreeOverlay(playing: player.isPlaying)
            }

            if page == .cover {""")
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
