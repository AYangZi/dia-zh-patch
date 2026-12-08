import runpy
from pathlib import Path
import unittest
report = runpy.run_path(str(Path(__file__).with_name("companion-report.py")))
def shot(version, groups, rows):
    return dict(schema=1, version=version, build="1", revision=1, groups=groups,
                commands=[dict(group=g, key=k, title=t, label=l) for g, k, t, l in rows])
class Coverage(unittest.TestCase):
    def test_matched_only(self):
        a = shot("1.1", ["View", "File", "Edit"],
                 [("View","Refresh","刷新","Refresh"), ("File","Close Tab","关闭","Close Tab"), ("Edit","Undo","撤销","Undo")])
        b = shot("1.2", ["View", "File"], [("View","Refresh","刷新","Reload"), ("File","New Tab","新建","New Tab")])
        rows, excluded = report["changes"](a,b)
        self.assertEqual([r[0] for r in rows], ["不再匹配", "新增匹配", "名称变化"])
        self.assertIn("Edit", excluded)
        self.assertNotIn("撤销", report["render"](a,b))
        self.assertIn("仅记录基线", report["render"](None,b))
        self.assertIn("无变化", report["render"](a,a))

    def test_bad_observation(self):
        s = shot("1.2", ["File"], [("File","New Tab","新建","New Tab")])
        with self.assertRaises(ValueError):
            report["changes"](s,dict(s, revision=2))
        with self.assertRaises(ValueError):
            report["validate"](dict(s,commands=s["commands"]*2))
        with self.assertRaises(ValueError):
            report["validate"](dict(s,groups=["History"]))

if __name__ == "__main__":
    unittest.main()
