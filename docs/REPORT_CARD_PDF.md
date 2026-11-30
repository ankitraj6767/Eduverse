# Private report-card PDF downloads

The student and guardian report routes have an optional `/pdf?version=N` child
endpoint. Version N must be the exact released version currently available to
the authenticated person. The API checks active school membership, exact
student or guardian linkage, and source withdrawal both before rendering and
again before returning bytes. A changed publication is not substituted into an
old request. Responses are attachments with a stable, non-identifying filename
and `Cache-Control: no-store`. Already saved copies cannot be remotely revoked.

The guardian child PDF route optionally accepts **both**
`X-Eduverse-Report-Cursor` (the canonical lowercase report UUID from the
released list) and `X-Eduverse-Report-Version` (canonical integer). The single
canonical `version` query value must match the second header. Neither header
means legacy behavior; partial, duplicate or malformed opt-in is rejected
with 400. A valid but unavailable card, release or link yields the same 404
as before, without an attachment. The server compares the requested cursor,
exact child and version before and after rendering. Exact clients must
require the fixed response header `X-Eduverse-Report-Selection: exact-v1`
on 200 and reject responses without it, including from older servers that
might ignore the paired headers. Do not fall back to a legacy request.

The renderer is disabled unless the operator explicitly configures
`EDU_REPORT_PDF_FONT_DIR` with a read-only directory containing trusted
`NotoSans-Regular.ttf`, `NotoSans-Bold.ttf`,
`NotoSansDevanagari-Regular.ttf`, and `NotoSansDevanagari-Bold.ttf`. For the
synthetic Ubuntu CI runner, the operating system's `fonts-noto-core` package
supplies these at `/usr/share/fonts/truetype/noto`. Do not accept uploaded fonts.
Aside from the four operator-configured embedded fonts, loading external assets
or emitting renderer files is forbidden; rendering stays in memory. The school
cannot attach XML, stylesheets, images, scripts, fonts or asset URLs. It supplies
only plain text and the allowed template section order. The A4 profile supports
the configured font coverage, not every writing system. Missing glyphs result in
unavailable download, not replacement marks; the private HTML report remains
available. Before enabling any new locale, test actual shaping and extraction.

Acceptance uses disposable names, multiple A4 pages, mixed Latin/Devanagari,
literal markup characters, exact points, ordered sections and structured PDF
output. Do not use browser cache or object-storage signed download URLs for this
route. HTML printing remains available if rendering is disabled or busy.
