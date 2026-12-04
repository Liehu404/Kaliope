extends Node
## 跨场景的一次性状态：从标谱器点「试玩」时会带上要自启动的歌。

var start_imported := ""      # 歌曲 id；主场景 _ready 时读取后清空
