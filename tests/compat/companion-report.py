"""Compare only known commands seen in official Dia on a disposable GitHub desktop."""
import argparse
import json
import re
from pathlib import Path


def validate(obj):
    if (obj["schema"] != 1 or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,3}", obj["version"])
            or not re.fullmatch(r"[0-9]+", obj["build"]) or not isinstance(obj["revision"], int)):
        raise ValueError("Invalid snapshot identity")
    groups = obj["groups"]
    known = {"Dia", "File", "Edit", "View", "Tabs", "Extensions"}
    if not groups or len(set(groups)) != len(groups) or set(groups) - known:
        raise ValueError("Unexpected groups")
    rows = {}
    for row in obj["commands"]:
        key = (row["group"], row["key"])
        if (key in rows or key[0] not in groups or not all(isinstance(row[k], str) and 0 < len(row[k]) <= 80
                and all(c.isprintable() for c in row[k]) for k in ("key", "title", "label"))):
            raise ValueError("Invalid matching result")
        rows[key] = row
    if not rows:
        raise ValueError("No known commands were seen")
    return rows


def changes(prev, curr):
    old, new = validate(prev), validate(curr)
    if prev["revision"] != curr["revision"]:
        raise ValueError("Snapshots use different catalogs")
    common = set(prev["groups"]) & set(curr["groups"])
    rows = []
    for key in sorted(set(old) | set(new)):
        if key[0] not in common:
            continue
        a, b = old.get(key), new.get(key)
        if a is None or b is None or a["label"] != b["label"]:
            rows.append(("新增匹配" if a is None else "不再匹配" if b is None else "名称变化",
                         key[0], (a or b)["title"], a["label"] if a else "—", b["label"] if b else "—"))
    return rows, sorted({"Dia", "File", "Edit", "View", "Tabs", "Extensions"} - common)


def render(prev, curr):
    def caption(o):
        return f"{o['version']} ({o['build']})"
    def safe(value):
        return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("|", "&#124;")
    validate(curr)
    heading = ["### Dia 中文菜单覆盖变化", "", f"当前：{caption(curr)}，匹配 {len(curr['commands'])} 项。"]
    if prev is None:
        return "\n".join(heading + ["无上一稳定版样本，本次仅记录基线。", ""])
    rows, excluded = changes(prev, curr)
    heading += [f"对照：{caption(prev)}，匹配 {len(prev['commands'])} 项。词表修订 {curr['revision']}。",
                "", "仅比较两个干净、未登录桌面都成功读取的固定菜单；新增或不再匹配不等同于功能新增或删除。"]
    if excluded:
        heading.append("未作对比的分组：" + "、".join(excluded) + "。")
    if set(prev["groups"]) & set(curr["groups"]):
        if rows:
            heading += ["", "| 变化 | 分组 | 中文命令 | 旧名称 | 新名称 |", "|---|---|---|---|---|"]
            heading += ["| " + " | ".join(map(safe, row)) + " |" for row in rows]
        else:
            heading += ["", "可对比分组中的已知命令无变化。"]
    else:
        heading += ["", "本次没有可对比的分组。"]
    return "\n".join(heading + [""])


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("current", type=Path)
    p.add_argument("--previous", type=Path)
    args = p.parse_args()
    current = json.loads(args.current.read_text())
    previous = json.loads(args.previous.read_text()) if args.previous is not None else None
    print(render(previous, current))
