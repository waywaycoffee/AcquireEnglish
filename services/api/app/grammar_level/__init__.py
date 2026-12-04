"""grammar_level：多邻国式语法闯关的后端包。

对外只暴露 grammar_router 与 GrammarService，其余模块是实现细节。
注意：这里不要把 router 直接绑成包属性名，否则会遮蔽 router 子模块，
测试里 `import grammar_level.router` 会拿到 APIRouter 而不是模块。
"""
from .router import router as grammar_router, writing_router
from .service import GrammarService, PackError

__all__ = ["grammar_router", "writing_router", "GrammarService", "PackError"]
