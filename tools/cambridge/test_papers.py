import unittest
from tools.cambridge.papers import definition, pages


class PaperTest(unittest.TestCase):
    def test_sets(self):
        total = 0
        unique = set()
        for level, count, shape in [
            ('ket',6,[[6,7,5,6,6,1,1],[5]*5,[1,1]]),
            ('pet',6,[[5,5,5,5,6,6],[1,1],[7,6,6,6],[1]*4]),
            ('fce',4,[[8,8,8,6,6,6,10],[1,1],[8,10,5,7],[1]*4]),
        ]:
            for i in range(count):
                code = level + (str(i+1) if i else '')
                _, name, papers = definition(code)
                self.assertNotIn((level,name),unique)
                unique.add((level,name))
                self.assertEqual([[len(k) for p,m,k in row] for row in papers],shape)
                for row in papers:
                    for pg,mode,keys in row:
                        if mode != -2:
                            self.assertTrue(pages(pg))
                        if mode >= 0:
                            total += len(keys)
                        for k in keys:
                            self.assertTrue(k.strip())
                            if mode>0:
                                self.assertIn(k,'ABCDEFGH'[:mode])
        self.assertEqual(total,1000)
