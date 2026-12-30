"""Synthetic local Git/event checks; no network or candidate execution."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("guard", Path(__file__).with_name("reviewed_admission_form_fixture_candidate.py"))
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)

class Tests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.git("init", "-q")
        self.git("config", "user.name", "Synthetic Test")
        self.git("config", "user.email", "test@example.invalid")
        self.git("remote", "add", "origin", guard.ORIGIN)
        self.before = b"\n".join(x[0] for x in guard.LITERAL[guard.FIXTURE]) + b"\n"
        self.write(guard.FIXTURE, self.before)
        self.write("retained", b"constant\n")
        self.actual = self.commit()
        self.actual_tree = self.git("rev-parse", "HEAD^{tree}")
        for p in guard.CONTROL_PATHS:
            self.write(p, b"synthetic reviewed control\n")
        self.base = self.commit()
        self.write(guard.FIXTURE, guard.literal_expected(guard.FIXTURE, self.before))
        for p in guard.ADDED:
            self.write(p, ("synthetic new input: " + p + "\n").encode())
        self.head = self.commit()
        self.tree = self.git("rev-parse", "HEAD^{tree}")
        self.value = {"version":1, "base":self.base,"candidate":self.head,"tree":self.tree,"paths":sorted({guard.FIXTURE,*guard.ADDED})}
        self.git("checkout", "--detach", self.base)
        self.write(guard.MANIFEST,json.dumps(self.value).encode())
        self.selection = self.commit()
        self.git("checkout","--detach",self.selection)
        self.patch = patch.multiple(guard, ACTUAL=self.actual, ACTUAL_TREE=self.actual_tree,
            PINS=(self.git("rev-parse", self.actual+":"+guard.FIXTURE),self.git("rev-parse",self.head+":"+guard.FIXTURE)),
            ADDED={p:self.git("rev-parse",self.head+":"+p) for p in guard.ADDED},
            RETAINED={"retained":self.git("rev-parse",self.actual+":retained")})
        self.patch.start()
        self.addCleanup(self.patch.stop)

    def git(self, *args):
        return subprocess.run(["/usr/bin/git","-C",str(self.root),"-c","core.hooksPath=/dev/null",*args],
            check=True,capture_output=True,text=True,timeout=30,
            env={**{k:v for k,v in os.environ.items() if not k.startswith("GIT_")},
                 "GIT_CONFIG_NOSYSTEM":"1","GIT_CONFIG_GLOBAL":"/dev/null","GIT_TERMINAL_PROMPT":"0"}).stdout.strip()
    def write(self,p,raw):
        location=self.root/p
        location.parent.mkdir(parents=True,exist_ok=True)
        location.write_bytes(raw)
    def commit(self):
        self.git("add","--all")
        self.git("commit","-qm","synthetic")
        return self.git("rev-parse","HEAD")
    def test_draft_refuses_before_context(self):
        with patch.object(guard,"DRAFT_ONLY",True), patch.object(guard,"context") as context, patch.object(guard.sys,"argv",["guard","manifest","--control",str(self.root)]), patch.object(guard.sys,"stderr"):
            self.assertEqual(guard.main(),1)
            context.assert_not_called()
    def test_active_manifest_and_verify_separate_checkout(self):
        self.assertIs(guard.DRAFT_ONLY, False)
        with tempfile.TemporaryDirectory() as other:
            candidate = Path(other)/"candidate"
            event_path = Path(other)/"event.json"
            self.git("clone","--local","--no-hardlinks","--no-checkout",str(self.root),str(candidate))
            def cand(*args):
                return subprocess.run(["/usr/bin/git","-C",str(candidate),"-c","core.hooksPath=/dev/null",*args],
                    check=True,capture_output=True,text=True,timeout=30,
                    env={**{k:v for k,v in os.environ.items() if not k.startswith("GIT_")},
                         "GIT_CONFIG_NOSYSTEM":"1","GIT_CONFIG_GLOBAL":"/dev/null","GIT_TERMINAL_PROMPT":"0"}).stdout.strip()
            cand("remote","set-url","origin",guard.ORIGIN)
            cand("checkout","--detach",self.head)
            event={"before":self.base,"after":self.selection,"ref":"refs/heads/main","forced":False,"created":False,"deleted":False,"repository":{"full_name":guard.REPO}}
            event_path.write_text(json.dumps(event),encoding="utf-8")
            env={"GITHUB_ACTIONS":"true","RUNNER_ENVIRONMENT":"github-hosted","GITHUB_EVENT_NAME":"push","GITHUB_REPOSITORY":guard.REPO,"GITHUB_REF":"refs/heads/main","GITHUB_WORKFLOW_REF":guard.REPO+"/"+guard.WORKFLOW+"@refs/heads/main","GITHUB_WORKFLOW_SHA":self.selection,"GITHUB_SHA":self.selection,"GITHUB_RUN_ATTEMPT":"1","GITHUB_EVENT_PATH":str(event_path)}
            with patch.dict(os.environ,env,clear=True), patch.object(guard.sys,"stdout") as output:
                with patch.object(guard.sys,"argv",["guard","manifest","--control",str(self.root)]):
                    self.assertEqual(guard.main(),0)
                    output.write.assert_any_call("candidate="+self.head)
                with patch.object(guard.sys,"argv",["guard","verify","--control",str(self.root),"--candidate",str(candidate)]):
                    self.assertEqual(guard.main(),0)
    def test_exact(self):
        self.assertEqual(guard.control(self.root,self.selection),self.value)
        self.git("checkout","--detach",self.head)
        guard.candidate(self.root,self.value)
    def test_wrong_manifest_and_parent(self):
        for alteration in ({"paths":[]},{"candidate":self.base},{"tree":self.actual_tree},{"version":True}):
            with self.assertRaises(guard.Refused):
                value={**self.value,**alteration}
                if "tree" in alteration:
                    self.git("checkout","--detach",self.head)
                    guard.candidate(self.root,value)
                else:
                    guard.manifest_value(json.dumps(value).encode())
    def test_candidate_extra_or_changed_or_missing(self):
        for path,payload in [("extra",b"unexpected"),(guard.FIXTURE,b"wrong"),*[(p,b"changed") for p in guard.ADDED],*[(p,None) for p in guard.ADDED],("retained",b"drift")]:
            self.git("checkout","--detach",self.head)
            if payload is None:
                (self.root/path).unlink()
            else:
                self.write(path,payload)
            self.git("add","--all")
            tree=self.git("write-tree")
            invalid=self.git("commit-tree",tree,"-p",self.base,"-m","invalid")
            self.git("checkout","--detach",invalid)
            with self.assertRaises(guard.Refused):
                guard.candidate(self.root,{**self.value,"candidate":invalid,"tree":tree})
    def test_control_extra(self):
        self.git("checkout","--detach",self.base)
        self.write(guard.MANIFEST,json.dumps(self.value).encode())
        self.write("extra",b"unexpected")
        invalid=self.commit()
        self.git("checkout","--detach",invalid)
        with self.assertRaises(guard.Refused):
            guard.control(self.root,invalid)
    def test_dirty_and_mode(self):
        self.git("checkout","--detach",self.head)
        self.write("extra",b"dirty")
        with self.assertRaises(guard.Refused):
            guard.candidate(self.root,self.value)
        (self.root/"extra").unlink()
        self.git("update-index","--chmod=+x",guard.FIXTURE)
        tree=self.git("write-tree")
        invalid=self.git("commit-tree",tree,"-p",self.base,"-m","bad mode")
        self.git("checkout","--detach",invalid)
        with self.assertRaises(guard.Refused):
            guard.candidate(self.root,{**self.value,"candidate":invalid,"tree":tree})
    def test_literal_inverse(self):
        with self.assertRaises(guard.Refused):
            guard.literal_expected(guard.FIXTURE,self.before+self.before)
        with self.assertRaises(guard.Refused):
            guard.literal_expected(guard.FIXTURE,b"wrong")
        inverse=guard.literal_expected(guard.FIXTURE,self.before)
        for a,b in reversed(guard.LITERAL[guard.FIXTURE]):
            inverse=inverse.replace(b,a)
        self.assertEqual(inverse,self.before)
    def test_context_and_payload(self):
        env={"GITHUB_ACTIONS":"true","RUNNER_ENVIRONMENT":"github-hosted","GITHUB_EVENT_NAME":"push","GITHUB_REPOSITORY":guard.REPO,"GITHUB_REF":"refs/heads/main","GITHUB_WORKFLOW_REF":guard.REPO+"/"+guard.WORKFLOW+"@refs/heads/main","GITHUB_WORKFLOW_SHA":self.selection,"GITHUB_SHA":self.selection,"GITHUB_RUN_ATTEMPT":"1"}
        self.assertEqual(guard.context(env),self.selection)
        for key,val in [("GITHUB_RUN_ATTEMPT","2"),("GITHUB_EVENT_NAME","pull_request"),("GITHUB_WORKFLOW_SHA",self.actual),("GITHUB_REF","refs/heads/other"),("RUNNER_ENVIRONMENT","self-hosted")]:
            with self.assertRaises(guard.Refused):
                guard.context({**env,key:val})
        event={"before":self.base,"after":self.selection,"ref":"refs/heads/main","forced":False,"created":False,"deleted":False,"repository":{"full_name":guard.REPO}}
        guard.event_payload(json.dumps(event).encode(),self.base,self.selection)
        for key,val in [("forced",True),("created",True),("deleted",True),("before",self.actual),("after",self.head),("repository",{"full_name":"other/repo"})]:
            with self.assertRaises(guard.Refused):
                guard.event_payload(json.dumps({**event,key:val}).encode(),self.base,self.selection)
    def test_duplicate_manifest_fields(self):
        with self.assertRaises(guard.Refused):
            guard.manifest_value(b'{"version":1,"version":1}')

if __name__ == "__main__":
    unittest.main()
