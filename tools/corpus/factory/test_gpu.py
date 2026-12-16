import subprocess
import sys
from unittest import TestCase
from unittest.mock import Mock
from tempfile import TemporaryDirectory
from pathlib import Path

from . import engine as e, gpu, rpc, worker
from .test_engine import GOOD, example


class LocalTests(TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / "store.sqlite3"
        cx = e.connect(self.path)
        self.db = cx.__enter__()
        self.addCleanup(cx.__exit__, None,None,None)
        e.initialize(self.db)
        e.seed(self.db, [(s,"pick up","lift","test",1,None) for s in "ab"])
        self.jobs = [e.enqueue(self.db,s) for s in "ab"]
        self.request = dict(batch="gpu-test",jobs=self.jobs[:1],max_calls=2)

    def run_pipe(self, model):
        script = Path(gpu.__file__).with_name("gpu_worker.py")
        code = "import sys;sys.path.insert(0,sys.argv[1]);import gpu_worker;gpu_worker.serve(gpu_worker.Path(sys.argv[2]))"
        with subprocess.Popen([sys.executable,"-c",code,str(script.parent),str(self.path)],
                              stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True) as p:
            return gpu.exchange(p,self.request,model)

    def test_end_to_end(self):
        m = Mock()
        m.ask.side_effect = [example(), GOOD]
        self.assertEqual(self.run_pipe(m)["status"], {"review":1})
        stats = rpc.dispatch(self.db,dict(op="stats"))
        self.assertEqual((stats["enabled"],stats["local_requests"],stats["costs"]),(0,2,[]))

    def test_disconnect(self):
        self.request["jobs"] = self.jobs
        m = Mock()
        m.ask.side_effect = TimeoutError()
        with self.assertRaises(TimeoutError):
            self.run_pipe(m)
        stats = rpc.dispatch(self.db,dict(op="stats"))
        self.assertEqual(stats["jobs"],{"queued":1,"deferred":1})
        self.assertEqual(stats["local_requests"],1)
        self.assertEqual(self.db.execute("select enabled from budget").fetchone()[0],0)

    def test_no_paid_fallback(self):
        with self.assertRaises(ValueError):
            worker.start(self.path,self.request)
        with self.assertRaises(ValueError):
            worker.start(self.path,self.request,local=True)
        for ip,name in [("8.8.8.8","test"),("127.0.0.1","test:cloud")]:
            with self.assertRaises(ValueError):
                gpu.Ollama(ip,name)

    def test_require_gpu(self):
        m = gpu.Ollama("127.0.0.1","test")
        m.api = Mock(side_effect=[{"models":[{"name":"test"}]}, {},
                                  {"message":{"content":'{"ok":true}'}},
                                  {"models":[{"name":"test","size_vram":0}]}])
        with self.assertRaises(RuntimeError):
            m.check()
