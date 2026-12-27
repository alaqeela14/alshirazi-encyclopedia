from __future__ import annotations
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

from docx import Document
from docx.oxml import OxmlElement
from docx.oxml.ns import qn

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_library import extract_pages, build_epub

FOOTNOTES_XML = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:footnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:footnote w:type="separator" w:id="-1"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>
  <w:footnote w:id="1"><w:p><w:r><w:t>هذه حاشية اختبارية محفوظة.</w:t></w:r></w:p></w:footnote>
</w:footnotes>'''.encode("utf-8")

class FootnotePreservationTest(unittest.TestCase):
    def test_docx_footnote_survives_epub_conversion(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "sample.docx"
            doc = Document()
            paragraph = doc.add_paragraph()
            paragraph.add_run("نص المتن")
            run = OxmlElement("w:r")
            reference = OxmlElement("w:footnoteReference")
            reference.set(qn("w:id"), "1")
            run.append(reference)
            paragraph._p.append(run)
            doc.save(source)

            rewritten = root / "rewritten.docx"
            with zipfile.ZipFile(source) as original, zipfile.ZipFile(rewritten, "w", zipfile.ZIP_DEFLATED) as output:
                for item in original.infolist():
                    output.writestr(item, original.read(item.filename))
                output.writestr("word/footnotes.xml", FOOTNOTES_XML)

            _, pages = extract_pages(rewritten)
            all_blocks = [block for page in pages for block in page]
            self.assertTrue(any("@@FN:1@@" in value for tag, value in all_blocks if tag != "footnote"))
            self.assertIn(("footnote", "1||هذه حاشية اختبارية محفوظة."), all_blocks)

            epub_path = build_epub(1, pages, "كتاب الاختبار", root)
            with zipfile.ZipFile(epub_path) as archive:
                page = archive.read("EPUB/page0001.xhtml").decode("utf-8")
            self.assertIn('epub:type="noteref"', page)
            self.assertIn('epub:type="footnote"', page)
            self.assertIn("هذه حاشية اختبارية محفوظة.", page)
            self.assertIn('href="#fnref-1-1"', page)

if __name__ == "__main__":
    unittest.main()
