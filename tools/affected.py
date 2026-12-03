"""Git の比較元から影響するステージ・GL プログラム・ShaderKey を表示する"""

import argparse

from lib.affected import select
from lib.iris_shader_keys import consumers
from lib.paths import SHADERS


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ref", metavar="REF", help="比較元の Git コミット")
    args = parser.parse_args()
    impact = select(SHADERS, args.ref)
    impact.report()
    for path in sorted(impact.files):
        print(f"  {path}")
    if impact.broad:
        return
    for label, stages in [("旧版", impact.before), ("検査する版", impact.after)]:
        if stages:
            print(f"{label}のステージ:")
            for stage in sorted(stages):
                print(f"  {stage}")
    for world, programs in sorted(impact.by_world.items()):
        for program in sorted(programs):
            print(f"  GL {world}/{program} (検査で選んだ全設定)")
            for loader in ("latest", "mid", "1.7.6"):
                keys = consumers(program, loader)
                if keys:
                    print(f"    ShaderKey [{loader}、fallback 候補を含む]: {', '.join(keys)}")


if __name__ == "__main__":
    main()
