"""リポジトリの場所 (tools/ 配下のスクリプトが共通で使う)"""

import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SHADERS = ROOT / "shaders"
CACHE = Path(os.environ.get("RAY_TOOLS_CACHE", ROOT / "tools/.cache"))
