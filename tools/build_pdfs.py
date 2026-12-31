#!/usr/bin/env python3
"""Build LAXIVO chapter PDFs from structured JSON content.

Only chapters and versions explicitly marked "published" are generated.
Run: python tools/build_pdfs.py
Output: dist/pdfs/<chapter-key>/<version-key>.pdf
"""
from __future__ import annotations

import json
import re
from pathlib import Path
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (
    SimpleDocTemplate, Paragraph, Spacer, PageBreak, Table, TableStyle,
    KeepTogether, HRFlowable
)
from reportlab.platypus.tableofcontents import TableOfContents

ROOT = Path(__file__).resolve().parents[1]
CONTENT_DIR = ROOT / "content" / "chapters"
OUTPUT_DIR = ROOT / "dist" / "pdfs"
NAVY = colors.HexColor("#10233F")
BLUE = colors.HexColor("#1479C9")
PALE = colors.HexColor("#EAF3FB")
MUTED = colors.HexColor("#62748A")


def register_fonts():
    """Use an embedded Unicode font so Greek letters and math symbols render reliably."""
    regular = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
    bold = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
    if Path(regular).exists() and Path(bold).exists():
        pdfmetrics.registerFont(TTFont("LaxivoSans", regular))
        pdfmetrics.registerFont(TTFont("LaxivoSans-Bold", bold))
        pdfmetrics.registerFontFamily(
            "LaxivoSans", normal="LaxivoSans", bold="LaxivoSans-Bold",
            italic="LaxivoSans", boldItalic="LaxivoSans-Bold"
        )
        return "LaxivoSans", "LaxivoSans-Bold"
    return "Helvetica", "Helvetica-Bold"


FONT, FONT_BOLD = register_fonts()


def clean_markup(value: object) -> str:
    """Escape text and convert simple math notation to ReportLab inline markup."""
    text = escape(str(value or ""))
    text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"\*(.+?)\*", r"<i>\1</i>", text)
    text = re.sub(r"\^(-?\d+)", r"<super>\1</super>", text)
    text = re.sub(r"_(-?\d+)", r"<sub>\1</sub>", text)
    return text.replace("\n", "<br/>")


class LaxivoDocTemplate(SimpleDocTemplate):
    """Collect section headings for a clickable/page-numbered contents list."""
    def afterFlowable(self, flowable):
        if not isinstance(flowable, Paragraph):
            return
        style_name = flowable.style.name
        if style_name not in ("LaxivoH1", "LaxivoH2"):
            return
        text = flowable.getPlainText()
        key = f"toc-{self.page}-{abs(hash((text, self.page)))}"
        self.canv.bookmarkPage(key)
        level = 0 if style_name == "LaxivoH1" else 1
        if level == 0:
            self.canv.addOutlineEntry(text, key, level=0, closed=False)
        self.notify("TOCEntry", (level, text, self.page, key))


def make_styles():
    base = getSampleStyleSheet()
    return {
        "brand": ParagraphStyle(
            "LaxivoBrand", parent=base["Normal"], fontName=FONT_BOLD,
            fontSize=11, leading=15, textColor=BLUE, spaceAfter=8
        ),
        "tocTitle": ParagraphStyle(
            "LaxivoTOCTitle", parent=base["Heading1"], fontName=FONT_BOLD,
            fontSize=18, leading=23, textColor=NAVY, spaceAfter=9
        ),
        "cover": ParagraphStyle(
            "LaxivoCover", parent=base["Title"], fontName=FONT_BOLD,
            fontSize=27, leading=33, textColor=NAVY, alignment=TA_LEFT,
            spaceAfter=12
        ),
        "subtitle": ParagraphStyle(
            "LaxivoSubtitle", parent=base["Normal"], fontName=FONT, fontSize=12,
            leading=18, textColor=MUTED, spaceAfter=8
        ),
        "h1": ParagraphStyle(
            "LaxivoH1", parent=base["Heading1"], fontName=FONT_BOLD,
            fontSize=18, leading=23, textColor=NAVY, spaceBefore=14, spaceAfter=9
        ),
        "h2": ParagraphStyle(
            "LaxivoH2", parent=base["Heading2"], fontName=FONT_BOLD,
            fontSize=12, leading=16, textColor=BLUE, spaceBefore=10, spaceAfter=5
        ),
        "body": ParagraphStyle(
            "LaxivoBody", parent=base["BodyText"], fontName=FONT, fontSize=9.5,
            leading=15, textColor=colors.HexColor("#26364A"), spaceAfter=7
        ),
        "small": ParagraphStyle(
            "LaxivoSmall", parent=base["BodyText"], fontName=FONT, fontSize=8,
            leading=11, textColor=MUTED, spaceAfter=4
        ),
        "formula": ParagraphStyle(
            "LaxivoFormula", parent=base["BodyText"], fontName=FONT_BOLD,
            fontSize=10, leading=16, textColor=NAVY
        ),
        "question": ParagraphStyle(
            "LaxivoQuestion", parent=base["BodyText"], fontName=FONT, fontSize=9.5,
            leading=14, textColor=NAVY, spaceAfter=3
        ),
    }


def add_page_chrome(canvas, doc):
    canvas.saveState()
    width, height = A4
    if doc.page > 1:
        canvas.setStrokeColor(colors.HexColor("#D9E3EE"))
        canvas.setLineWidth(0.5)
        canvas.line(18 * mm, height - 15 * mm, width - 18 * mm, height - 15 * mm)
        canvas.setFont("Helvetica-Bold", 8)
        canvas.setFillColor(NAVY)
        canvas.drawString(18 * mm, height - 11.5 * mm, "LAXIVO")
        canvas.setFont("Helvetica", 8)
        canvas.setFillColor(MUTED)
        canvas.drawRightString(width - 18 * mm, height - 11.5 * mm, doc.chapter_title)
    canvas.setStrokeColor(colors.HexColor("#D9E3EE"))
    canvas.line(18 * mm, 14 * mm, width - 18 * mm, 14 * mm)
    canvas.setFont("Helvetica", 8)
    canvas.setFillColor(MUTED)
    canvas.drawString(18 * mm, 9 * mm, "LAXIVO • Learn with clarity. Progress with purpose.")
    canvas.drawRightString(width - 18 * mm, 9 * mm, f"Page {doc.page}")
    canvas.restoreState()


def p(text, style):
    return Paragraph(clean_markup(text), style)


def render_blocks(story, blocks, styles):
    for block in blocks or []:
        kind = block.get("type", "paragraph")
        title = block.get("title")
        if title:
            story.append(p(title, styles["h2"]))
        if kind in ("paragraph", "definition", "note"):
            story.append(p(block.get("text", ""), styles["body"]))
        elif kind == "bullets":
            for item in block.get("items", []):
                story.append(p("•  " + str(item), styles["body"]))
        elif kind == "formulas":
            rows = []
            for item in block.get("items", []):
                rows.append([p(item, styles["formula"])])
            if rows:
                table = Table(rows, colWidths=[168 * mm], hAlign="LEFT")
                table.setStyle(TableStyle([
                    ("BACKGROUND", (0, 0), (-1, -1), PALE),
                    ("BOX", (0, 0), (-1, -1), 0.5, colors.HexColor("#D6E5F2")),
                    ("INNERGRID", (0, 0), (-1, -1), 0.35, colors.white),
                    ("LEFTPADDING", (0, 0), (-1, -1), 9),
                    ("RIGHTPADDING", (0, 0), (-1, -1), 9),
                    ("TOPPADDING", (0, 0), (-1, -1), 7),
                    ("BOTTOMPADDING", (0, 0), (-1, -1), 7),
                ]))
                story.extend([table, Spacer(1, 7)])
        elif kind == "example":
            content = [p("Worked example", styles["h2"])]
            content.append(p("Question: " + block.get("question", ""), styles["body"]))
            if block.get("solution"):
                content.append(p("Solution: " + block["solution"], styles["body"]))
            if block.get("answer"):
                content.append(p("Answer: " + block["answer"], styles["formula"]))
            table = Table([[content]], colWidths=[168 * mm], hAlign="LEFT")
            table.setStyle(TableStyle([
                ("BACKGROUND", (0, 0), (-1, -1), colors.HexColor("#F7FAFD")),
                ("BOX", (0, 0), (-1, -1), 0.6, colors.HexColor("#D6E5F2")),
                ("LEFTPADDING", (0, 0), (-1, -1), 10),
                ("RIGHTPADDING", (0, 0), (-1, -1), 10),
                ("TOPPADDING", (0, 0), (-1, -1), 8),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
            ]))
            story.extend([table, Spacer(1, 8)])
        elif kind == "questions":
            for i, item in enumerate(block.get("items", []), 1):
                parts = [p(f"{i}. {item.get('question', '')}", styles["question"])]
                if block.get("include_answers", False) and item.get("answer"):
                    parts.append(p("Answer: " + item["answer"], styles["formula"]))
                if block.get("include_answers", False) and item.get("explanation"):
                    parts.append(p("Explanation: " + item["explanation"], styles["body"]))
                if len(parts) == 1:
                    parts.append(Spacer(1, 2))
                story.append(KeepTogether(parts))
        elif kind == "solutions":
            for i, item in enumerate(block.get("items", []), 1):
                parts = []
                if item.get("answer"):
                    parts.append(p(f"{i}. Answer: " + item["answer"], styles["formula"]))
                if item.get("explanation"):
                    parts.append(p("Explanation: " + item["explanation"], styles["body"]))
                if parts:
                    story.append(KeepTogether(parts))
        elif kind == "diagram":
            nodes = [str(x) for x in block.get("nodes", [])]
            rows = []
            for i, node in enumerate(nodes):
                rows.append([p(node, styles["formula"])])
                if i < len(nodes) - 1:
                    rows.append([p("↓", styles["h2"])])
            if rows:
                diagram = Table(rows, colWidths=[168 * mm], hAlign="LEFT")
                commands = [
                    ("BOX", (0, 0), (0, -1), 0.6, colors.HexColor("#D6E5F2")),
                    ("ALIGN", (0, 0), (0, -1), "CENTER"),
                    ("VALIGN", (0, 0), (0, -1), "MIDDLE"),
                    ("LEFTPADDING", (0, 0), (0, -1), 8),
                    ("RIGHTPADDING", (0, 0), (0, -1), 8),
                    ("TOPPADDING", (0, 0), (0, -1), 5),
                    ("BOTTOMPADDING", (0, 0), (0, -1), 5),
                ]
                for row_index in range(0, len(rows), 2):
                    commands.append(("BACKGROUND", (0, row_index), (0, row_index), PALE))
                for row_index in range(1, len(rows), 2):
                    commands.extend([
                        ("BACKGROUND", (0, row_index), (0, row_index), colors.white),
                        ("TOPPADDING", (0, row_index), (0, row_index), 0),
                        ("BOTTOMPADDING", (0, row_index), (0, row_index), 0),
                    ])
                diagram.setStyle(TableStyle(commands))
                story.extend([diagram, Spacer(1, 8)])
        elif kind == "divider":
            story.extend([Spacer(1, 4), HRFlowable(width="100%", color=colors.HexColor("#D9E3EE")), Spacer(1, 6)])


def build_one(source: Path, data: dict, version: dict):
    chapter = data["chapter"]
    chapter_key = chapter["key"]
    version_key = version["key"]
    out_dir = OUTPUT_DIR / chapter_key
    out_dir.mkdir(parents=True, exist_ok=True)
    output = out_dir / f"{version_key}.pdf"
    styles = make_styles()
    doc = LaxivoDocTemplate(
        str(output), pagesize=A4, rightMargin=21 * mm, leftMargin=21 * mm,
        topMargin=23 * mm, bottomMargin=21 * mm,
        title=f"{chapter['title']} — {version['label']}",
        author="LAXIVO"
    )
    doc.chapter_title = chapter["title"]
    story = [
        Spacer(1, 35 * mm),
        p("LAXIVO", styles["brand"]),
        p(chapter["title"], styles["cover"]),
        p(version["label"], styles["subtitle"]),
        HRFlowable(width="100%", color=BLUE, thickness=2),
        Spacer(1, 8 * mm),
        p(f"{chapter.get('class_level', '')}  •  {chapter.get('subject', '')}  •  {chapter.get('language', 'English')}", styles["subtitle"]),
        p(version.get("subtitle", "Chapter learning material"), styles["subtitle"]),
        p("Learn with clarity. Progress with purpose.", styles["brand"]),
        Spacer(1, 24 * mm),
        p("This material is generated from the approved LAXIVO content library.", styles["small"]),
        PageBreak(),
    ]
    toc = TableOfContents()
    toc.levelStyles = [
        ParagraphStyle("TOCLevel0", fontName=FONT_BOLD, fontSize=10, leading=15,
                       leftIndent=0, firstLineIndent=0, spaceBefore=5),
        ParagraphStyle("TOCLevel1", fontName=FONT, fontSize=8.5, leading=12,
                       leftIndent=14, firstLineIndent=0),
    ]
    story.extend([p("Contents", styles["tocTitle"]), toc, PageBreak()])
    render_blocks(story, data.get("shared_content", []), styles)
    for section in version.get("sections", []):
        story.append(p(section.get("title", "Section"), styles["h1"]))
        render_blocks(story, section.get("blocks", []), styles)
    doc.multiBuild(story, onFirstPage=add_page_chrome, onLaterPages=add_page_chrome)
    return output


def main():
    if not CONTENT_DIR.exists():
        print(f"No content directory found: {CONTENT_DIR}")
        return
    files = sorted(CONTENT_DIR.rglob("*.json"))
    generated = []
    skipped = 0
    for source in files:
        data = json.loads(source.read_text(encoding="utf-8"))
        if data.get("status") != "published":
            skipped += 1
            continue
        for version in data.get("versions", []):
            if version.get("status") != "published":
                skipped += 1
                continue
            generated.append(build_one(source, data, version))
    print(f"Generated {len(generated)} PDF(s); skipped {skipped} draft item(s).")
    for path in generated:
        print(path.relative_to(ROOT))


if __name__ == "__main__":
    main()
