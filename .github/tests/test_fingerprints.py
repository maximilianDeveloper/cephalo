#!/usr/bin/env python3
"""Tests for the two fingerprints of scripts/verbatim_check.py (--wording):
the line "Wording:", a chapter's words, and the line "Citations:", its
citations in order with an "ebd." read as the source it names, and its
reference list. A change of form leaves both as they are; another source,
another page, a citation removed or moved, a changed entry of the reference
list changes the second.

Usage, from the repository root: python3 -I .github/tests/test_fingerprints.py [-v]
Standard library only; the Word cases need python-docx and are skipped without it.
"""

import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / 'scripts' / 'verbatim_check.py'
_spec = importlib.util.spec_from_file_location('verbatim_check', SCRIPT)
vc = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(vc)

HEAD = '## 2 Grundlagen\n\n'
# {} is the second citation, {b} what stands between the two
TEXT = HEAD + 'Bäume kühlen die Stadt (Keller 2018, S. 44).{b} Zugleich steigt der Aufwand {}.\n'
BETWEEN = ' Das gilt vor allem nachts.'


class Base(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir, True)
        self.n = 0

    def prints(self, text, suffix='.md'):
        self.n += 1
        p = Path(self.dir, f'c{self.n}{suffix}')
        p.write_bytes(text.encode('utf-8'))
        return vc.fingerprints(p)

    def same(self, a, b, **kw):
        self.assertEqual(self.prints(a, **kw), self.prints(b, **kw), (a, b))

    def cited(self, a, b, **kw):
        """Only the line Citations differs."""
        x, y = self.prints(a, **kw), self.prints(b, **kw)
        self.assertEqual(x[0], y[0], (a, b))
        self.assertNotEqual(x[1], y[1], (a, b))

    def differs(self, a, b, **kw):
        self.assertNotEqual(self.prints(a, **kw), self.prints(b, **kw), (a, b))


class TestForm(Base):
    def pair(self, first, second, between=BETWEEN):
        return TEXT.format(first, b=between), TEXT.format(second, b=between)

    def test_ebd_for_the_source_it_names(self):
        for first, second in (('(Keller 2018, S. 45)', '(ebd., S. 45)'),
                              ('(Keller 2018, S. 45)', '(ebd., S.\\ 45)'),
                              ('(vgl. Keller 2018, S. 45)', '(vgl. ebd., S. 45)'),
                              ('(vgl. Keller 2018, S. 45 ff.)', '(vgl. ebd., S. 45ff.)'),
                              ('(Keller 2018, S. 45-47)', '(Ebenda, S. 45–47)'),
                              ('(Keller 2018, p. 45)', '(ibid., p. 45)'),
                              ('(Keller 2018: 45)', '(ebd.: 45)'),
                              ('(Keller 2018, S. 44)', '(ebd.)'),        # the page before it too
                              ('(Keller 2018, S. 45; Weber 2019, S. 3)', '(ebd., S. 45; Weber 2019, S. 3)')):
            with self.subTest(second):
                self.same(*self.pair(first, second))

    def test_notation(self):
        for first, second in (('(Weber 2019, S. 12)', '(Weber 2019, S.\\ 12)'),
                              ('(Weber 2019, S. 12)', '(Weber 2019, S.\u00a012)'),
                              ('(Weber 2019, S. 12-14)', '(Weber 2019, S. 12–14)'),
                              ('(Weber 2019, S. 12)', '(Weber 2019,\nS. 12)'),
                              ('(Weber und Nolte 2019, S. 12)', '(Weber/Nolte 2019, S. 12)'),
                              ('(Weber et al. 2019)', '(Weber u. a. 2019)'),
                              ('[@weber2019, S. 12]', '[@weber2019, S.\\ 12]')):
            with self.subTest(second):
                self.same(*self.pair(first, second))

    def test_a_chain_of_ebd(self):
        text = HEAD + 'A (Keller 2018, S. 4). B {}. C {}. D {}.\n'
        self.same(text.format('(Keller 2018, S. 5)', '(Keller 2018, S. 5)', '(Keller 2018, S. 9)'),
                  text.format('(ebd., S. 5)', '(ebd.)', '(ebd., S. 9)'))

    def test_ebd_after_a_citation_in_the_sentence(self):
        text = HEAD + 'Keller (2018, S. 4) misst nachts. Der Effekt hält an {}.\n'
        self.same(text.format('(Keller 2018, S. 5)'), text.format('(ebd., S. 5)'))
        self.cited(text.format('(Keller 2018, S. 5)'), text.format('(Weber 2018, S. 5)'))

    def test_a_citation_in_a_block_quote(self):
        text = HEAD + 'A (Keller 2018, S. 4).\n\n> Bäume kühlen ihre Umgebung stark {}\n'
        self.same(text.format('(Keller 2018, S. 5)'), text.format('(ebd., S. 5)'))
        self.cited(text.format('(Keller 2018, S. 5)'), text.format('(ebd., S. 6)'))


class TestContent(Base):
    def change(self, first, second, between=BETWEEN):
        self.cited(TEXT.format(first, b=between), TEXT.format(second, b=between))

    def test_another_source_page_or_none(self):
        for first, second in (('(Weber 2019, S. 12)', '(Weber 2020, S. 12)'),
                              ('(Weber 2019, S. 12)', '(Wagner 2019, S. 12)'),
                              ('(Weber 2019a, S. 12)', '(Weber 2019b, S. 12)'),
                              ('(Weber 2019, S. 12)', '(Weber 2019, S. 13)'),
                              ('(Weber 2019, S. 12)', '(Weber 2019)'),
                              ('(Weber 2019, S. 1-2)', '(Weber 2019, S. 12)'),
                              ('(Weber 2019, S. 12)', '(vgl. Weber 2019, S. 12)'),
                              ('(van Weber 2019, S. 12)', '(von Weber 2019, S. 12)'),
                              ('(Weber 2019, S. 12; Nolte 2020, S. 3)', '(Weber 2019, S. 3; Nolte 2020, S. 12)'),
                              ('(Weber 2019, S. 12; Nolte 2020, S. 3)', '(Weber 2019, S. 12)'),
                              ('(Weber 1922, S. 3, zit. nach Keller 2018, S. 5)', '(Weber 1922, S. 3)'),
                              ('[@weber2019, S. 12]', '[@weber2020, S. 12]'),
                              ('[@weber2019, S. 12]', '[@weber2019, S. 13]'),
                              ('(Weber 2019, S. 12)', '')):
            with self.subTest(second):
                self.change(first, second)

    def test_ebd_that_names_another_source(self):
        self.change('(Weber 2019, S. 12)', '(ebd., S. 12)')             # it now names Keller
        self.change('(Keller 2018, S. 12)', '(ebd., S. 13)')
        self.change('(Keller 2018)', '(ebd.)')                          # the whole work, now one page
        # a citation set between the two, or taken away before an ebd.
        weber = ' Nachts gilt das kaum (Weber 2019, S. 3).'
        self.cited(TEXT.format('(Keller 2018, S. 12)', b=weber), TEXT.format('(ebd., S. 12)', b=weber))
        self.cited(TEXT.format('(ebd., S. 12)', b=weber),
                   TEXT.format('(ebd., S. 12)', b=weber.replace(' (Weber 2019, S. 3)', '')))

    def test_a_moved_citation(self):
        self.cited(HEAD + 'Bäume kühlen (Keller 2018, S. 4). Der Wind weht.\n',
                   HEAD + 'Bäume kühlen. Der Wind weht (Keller 2018, S. 4).\n')

    def test_ebd_in_doubt_differs(self):
        # Something stands between the two, or before them, after which it is not clear what ebd. names.
        for between in (' Das misst auch das Amt (o. V. 2019).', ' Anders Weber 2019, S. 3 dazu.',
                        ' Das gilt nach § 5 (§ 5 BauGB).', ' Siehe unten (Tabelle 3, S. 12).',
                        ' Dazu mehr (vgl. S. 45).', ' Vgl. dazu [Weber 2019, S. 3].',
                        ' Beide sagen es (Keller 2018; Weber 2019).',
                        ' So Weber (Weber 1922, S. 3, zit. nach Keller 2018, S. 5).',
                        '\n\nQuelle: Statistisches Bundesamt\n\n',
                        '\n\n```{=openxml}\n<w:p><w:r><w:t>(Weber 2019, S. 3)</w:t></w:r></w:p>\n```\n\n'):
            with self.subTest(between):
                self.change('(Keller 2018, S. 45)', '(ebd., S. 45)', between)
        self.change('(Weber 2019, S. 3; Weber 2019, S. 5)', '(Weber 2019, S. 3; ebd., S. 5)')
        # the first citation of a file: nothing in it that ebd. could name
        self.cited(HEAD + 'A (Keller 2018, S. 4).\n', HEAD + 'A (ebd., S. 4).\n')

    def test_a_bracket_the_reader_does_not_know(self):
        for first, second in (('(o. V. 2019, S. 3)', '(o. V. 2020, S. 3)'), ('(destatis 2019)', '(destatis 2020)'),
                              ('(Weber [Hrsg.] 2019, S. 3)', '(Weber [Hrsg.] 2019, S. 4)'),
                              ('(2019)', '(2020)'), ('(S. 45)', '(S. 46)')):
            with self.subTest(second):
                self.differs(TEXT.format(first, b=BETWEEN), TEXT.format(second, b=BETWEEN))

    def test_a_raw_word_block(self):
        text = HEAD + 'A.\n\n```{=openxml}\n<w:p><w:r><w:t>Bäume (Weber 2019,</w:t></w:r><w:r><w:t> S. %s)</w:t></w:r></w:p>\n```\n'
        self.cited(text % 3, text % 4)

    def test_words(self):
        a, b = self.prints(TEXT.format('(Weber 2019)', b=BETWEEN)), self.prints(
            TEXT.format('(Weber 2019)', b=BETWEEN).replace('Aufwand', 'Ertrag'))
        self.assertNotEqual(a[0], b[0])
        self.assertEqual(a[1], b[1])


class TestFootnotes(Base):
    TEXT = HEAD + ('Bäume kühlen die Stadt.[^1] Das gilt nachts.[^2] Der Aufwand steigt.[^3]\n\n'
                   '[^1]: Vgl. Keller 2018, S. 44.\n[^2]: {}\n[^3]: {}\n')

    def pair(self, a, b):
        return self.TEXT.format(*a), self.TEXT.format(*b)

    def test_form(self):
        self.same(*self.pair(('Vgl. Keller 2018, S. 45.', 'Keller 2018, S. 46 f.'),
                             ('Vgl. ebd., S. 45.', 'Ebd., S.\\ 46 f.')))
        self.same(*self.pair(('Vgl. Keller 2018, S. 44.', 'Weber 2019, S. 3.'), ('Vgl. ebd.', 'Weber 2019, S. 3.')))

    def test_content(self):
        for a, b in ((('Weber 2019, S. 12.', 'x'), ('Ebd., S. 12.', 'x')),
                     (('Weber 2019, S. 12.', 'x'), ('Weber 2019, S. 13.', 'x')),
                     (('Weber 2019, S. 12.', 'Keller 2018, S. 3.'), ('Weber 2019, S. 12.', 'Ebd., S. 3.')),
                     (('Weber 2019, S. 12.', 'Weber 2019, S. 3.'), ('Weber 2020, S. 12.', 'Ebd., S. 3.'))):
            with self.subTest(b):
                self.cited(*self.pair(a, b))

    def test_doubt(self):
        # a note without a citation the script knows, a note with more than one, words beside it
        for second in ('Weber, Stadtgrün, S. 7.', 'Eigene Übersetzung.', 'Keller 2018, S. 5; anders Weber, Stadtgrün, S. 7.',
                       'Keller 2018, S. 5; Weber 2019, S. 7.', 'Keller 2018, S. 5. Anders Weber.'):
            with self.subTest(second):
                self.differs(*self.pair((second, 'Keller 2018, S. 9.'), (second, 'Ebd., S. 9.')))
        # from the text into a note, and the other way
        text = HEAD + 'Bäume kühlen (Keller 2018, S. 4). Das gilt nachts.[^1]\n\n[^1]: {}\n'
        self.differs(text.format('Keller 2018, S. 5.'), text.format('Ebd., S. 5.'))
        text = HEAD + 'Bäume kühlen.[^1] Das gilt nachts {}.\n\n[^1]: Keller 2018, S. 4.\n'
        self.differs(text.format('(Keller 2018, S. 5)'), text.format('(ebd., S. 5)'))

    def test_marks(self):
        text = self.TEXT.format('Weber 2019, S. 3.', 'Nolte 2020, S. 4.')
        self.differs(text, text.replace('nachts.[^2]', 'nachts.'))                     # a mark removed
        self.cited(text, text.replace('nachts.[^2]', 'nachts.').replace('Stadt.[^1]', 'Stadt.[^1][^2]'))   # moved
        self.cited(text, text.replace('Stadt.[^1]', 'Stadt.[^3]').replace('steigt.[^3]', 'steigt.[^1]'))   # exchanged
        self.same(text, text.replace('[^2]', '[^zwei]'))                              # another label

    def test_inline_note(self):
        text = HEAD + 'Bäume kühlen.^[Vgl. Keller 2018, S. 4.] Das gilt nachts.^[{}]\n'
        self.same(text.format('Keller 2018, S. 5.'), text.format('Ebd., S. 5.'))
        self.differs(text.format('Weber 2019, S. 5.'), text.format('Ebd., S. 5.'))

    def test_long_titles(self):
        self.differs(*self.pair(('Weber: Stadtgrün, Berlin 2018, S. 5.', 'x'), ('Ebd., S. 5.', 'x')))


class TestReferenceList(Base):
    LIST = ('# Literaturverzeichnis\n\nKeller, A. (2018): Stadtklima. Berlin, S. 12-34.\n\n'
            'Weber, B. (2019): Stadtgrün. Lindenfeld. https://doi.org/10.1000/ab-1.\n')

    def test_not_empty(self):
        words, cited = self.prints(self.LIST)
        self.assertEqual(words, 'none')
        self.assertRegex(cited, r'^[0-9a-f]{12}$')

    def test_a_changed_entry(self):
        for a, b in (('2018', '2017'), ('Stadtklima', 'Stadtwetter'), ('Berlin', 'Bonn'), ('12-34', '12-35'),
                     ('12-34', '1-234'), ('Keller, A.', 'Keller, B.'), ('ab-1', 'ab.1'),
                     ('Weber, B. (2019): Stadtgrün. Lindenfeld. https://doi.org/10.1000/ab-1.\n', '')):
            with self.subTest(b):
                self.assertIn(a, self.LIST)
                self.cited(self.LIST, self.LIST.replace(a, b))

    def test_layout(self):
        for new in (self.LIST.replace('12-34', '12–34'), self.LIST.replace('Stadtklima', '*Stadtklima*'),
                    self.LIST.replace('verzeichnis\n', 'verzeichnis {.unnumbered}\n'),
                    '```{=openxml}\n<w:p><w:bookmarkStart w:id="9001" w:name="_cephalo_back_matter_start"/>'
                    '<w:r><w:br w:type="page"/></w:r><w:bookmarkEnd w:id="9001"/></w:p>\n```\n\n' + self.LIST,
                    self.LIST.replace('verzeichnis\n', 'verzeichnis\n\n::: {custom-style="Bibliography"}') + '\n:::\n'):
            with self.subTest(new):
                self.same(self.LIST, new)

    def test_in_a_chapter(self):
        text = TEXT.format('(Weber 2019, S. 3)', b=BETWEEN) + '\n' + self.LIST
        self.cited(text, text.replace('Berlin', 'Bonn'))
        self.same(text, text.replace('12-34', '12–34'))

    def test_bibtex(self):
        bib = '@book{keller2018,\n  title = {Stadtklima},\n  year = {2018}\n}\n'
        self.same(bib, bib.replace('  ', '    '), suffix='.bib')
        self.cited(bib, bib.replace('{2018}', '{2017}'), suffix='.bib')


class TestOutput(Base):
    def run_script(self, *args, script=SCRIPT):
        p = subprocess.run([sys.executable, '-I', str(script)] + list(args), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return p.returncode, p.stdout.decode('utf-8'), p.stderr.decode('utf-8')

    def write(self, name, text):
        p = Path(self.dir, name)
        p.write_text(text, encoding='utf-8')
        return str(p)

    def test_the_report_has_the_same_two_values(self):
        a = self.write('a.md', TEXT.format('(Weber 2019)', b=BETWEEN))
        src = self.write('s.txt', 'Ein ganz anderer Text über die Stadt am Meer.')
        code, out, _ = self.run_script('--wording', a, a)
        self.assertEqual((code, len(out.splitlines())), (0, 4))
        values = [x.split()[:2] for x in out.splitlines()]
        self.assertEqual([v[0] for v in values], ['Wording:', 'Citations:'] * 2)
        report = self.run_script(a, src)[1]
        for name, value in values[:2]:
            self.assertIn(f'  {name} {value} (', report)

    def test_no_citation_and_no_text(self):
        self.assertEqual(self.prints('Ein Satz ohne Beleg.\n')[1], 'none')
        self.assertEqual(self.prints('\n'), ('none', 'none'))

    def test_without_the_citation_reader_every_change_shows(self):
        script = Path(self.dir, 'verbatim_check.py')
        shutil.copy(str(SCRIPT), str(script))
        values = []
        for text in ('(Keller 2018, S. 5)', '(ebd., S. 5)', '(Keller 2018,  S. 5)'):
            code, out, err = self.run_script('--wording', self.write('x.md', TEXT.format(text, b=BETWEEN)), script=script)
            self.assertEqual((code, err), (0, ''))
            values.append(out.splitlines()[1].split()[1])
        self.assertNotEqual(values[0], values[1])
        self.assertEqual(values[0], values[2])

    def test_a_long_chapter_is_quick(self):
        import time
        text = HEAD + ''.join(f'Satz {n} über die Stadt ( [ „ (Keller 2018, S. {n}). Und weiter (ebd., S. {n}).[^{n}]\n\n[^{n}]: Weber 2019, S. {n}.\n\n'
                              for n in range(700))
        t = time.time()
        self.prints(text)
        self.assertLess(time.time() - t, 20)

    def test_word_chapter(self):
        try:
            from docx import Document
        except ImportError:
            self.skipTest('python-docx not installed')
        values = []
        for cited, cell in (('(Weber 2019, S. 12)', 'x'), ('(Weber 2019, S.\u00a012)', 'x'), ('(Weber 2019, S. 13)', 'x'),
                            ('(Weber 2019, S. 12)', '(Keller 2018)')):
            d = Document()
            d.add_paragraph(f'Der Aufwand steigt {cited}.')
            d.add_table(1, 1).cell(0, 0).text = cell
            p = Path(self.dir, 'w.docx')
            d.save(str(p))
            values.append(vc.fingerprints(p))
        self.assertEqual(values[0], values[1])
        self.assertEqual([v[0] for v in values], [values[0][0]] * 4)
        self.assertEqual(len({v[1] for v in values}), 3)


if __name__ == '__main__':
    unittest.main()
