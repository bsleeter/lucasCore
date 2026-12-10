# =============================================================================
# build-quick-start.R - the web page of the Quick Start guide, from its Markdown
# =============================================================================
# quick-start.md is the source: GitHub renders it in the repo view. This writes quick-start.html beside it, styled like the User
# Guide and the blueprints (docs/blueprint/style.R: the same colour tokens and fonts), for GitHub Pages. The pictures are the User
# Guide's figures (images/) and the two diagrams in quickstart/.
#   Rscript docs/guide/build-quick-start.R [--guide=<url>] [--out=<file>]
# --guide: where the User Guide links point. Default index.html (the guide's page beside this one), with the section anchors kept.
#          Another address (a copy of the page hosted away from the guide) gets the links without anchors.
# --out:   the file to write. Default quick-start.html beside the Markdown.
# The Markdown this reads is a small subset, checked as it goes: #, ## and ### headings, paragraphs, numbered and bulleted lists (a
# bulleted list indented under a numbered item), tables, block quotes, an image on a line of its own with its caption as the next
# paragraph in italics, and bold, italics, code and links inside text. A step is a heading "## Step N. Title": its pictures go beside
# its text on a wide screen. Anything else stops the build.
# =============================================================================
here <- tryCatch(dirname(normalizePath(sub("--file=", "", grep("--file=", commandArgs(FALSE), value = TRUE)))), error = function(e) "docs/guide")
source(file.path(here, "..", "blueprint", "style.R"))
args <- commandArgs(TRUE); arg <- function(k, d) { v <- sub(paste0("^--", k, "="), "", grep(paste0("^--", k, "="), args, value = TRUE)); if (length(v)) v[1] else d }
GUIDE <- arg("guide", "index.html"); OUT <- arg("out", file.path(here, "quick-start.html"))
md <- readLines(file.path(here, "quick-start.md"), warn = FALSE, encoding = "UTF-8")

# ---- inline text ----------------------------------------------------------------------------------------------------------------------
href <- function(u) { if (grepl("^user-guide\\.md", u)) { a <- sub("^user-guide\\.md", "", u); if (GUIDE == "index.html") paste0(GUIDE, a) else GUIDE } else u }
inline <- function(s) { s <- esc(s)
  code <- regmatches(s, gregexpr("`[^`]+`", s))[[1]]; s <- gsub("`[^`]+`", "\u0001", s)     # code is set aside so its text is left alone
  s <- gsub("\\*\\*([^*]+)\\*\\*", "<strong>\\1</strong>", s); s <- gsub("\\*([^*]+)\\*", "<em>\\1</em>", s)
  m <- gregexpr("\\[([^]]+)\\]\\(([^)]+)\\)", s); l <- regmatches(s, m)[[1]]
  regmatches(s, m) <- list(vapply(l, function(x) sprintf('<a href="%s">%s</a>', href(sub("^\\[[^]]+\\]\\(([^)]+)\\)$", "\\1", x)), sub("^\\[([^]]+)\\]\\(.*$", "\\1", x)), ""))
  for (c in code) s <- sub("\u0001", sprintf("<code>%s</code>", substr(c, 2, nchar(c) - 1)), s, fixed = TRUE)
  s }
slug <- function(s) gsub("^-|-$", "", gsub("[^a-z0-9]+", "-", tolower(s)))

# ---- blocks: runs of lines between blank lines ---------------------------------------------------------------------------------------
grp <- cumsum(!nzchar(trimws(md))); blocks <- lapply(split(md, grp), function(b) b[nzchar(trimws(b))]); blocks <- blocks[lengths(blocks) > 0]
kind <- vapply(blocks, function(b) { f <- b[1]
  if (grepl("^#{1,3} ", f)) "h" else if (grepl("^\\|", f)) "table" else if (grepl("^> ", f)) "quote" else if (grepl("^[0-9]+\\. ", f)) "ol"
  else if (grepl("^- ", f)) "ul" else if (grepl("^!\\[", f)) "img" else "p" }, "")
is_caption <- function(i) i <= length(blocks) && kind[i] == "p" && length(blocks[[i]]) == 1 && grepl("^\\*[^*].*\\*$", blocks[[i]])
cells <- function(r) trimws(strsplit(sub("\\|\\s*$", "", sub("^\\|", "", r)), "|", fixed = TRUE)[[1]])
block_html <- function(i) { b <- blocks[[i]]
  switch(kind[i],
    table = { h <- cells(b[1]); rows <- lapply(b[-(1:2)], cells)
      if (any(lengths(rows) != length(h))) stop("a table row has the wrong number of cells: ", b[1])
      paste0('<div class="tbl"><table><thead><tr>', paste0("<th>", inline(h), "</th>", collapse = ""), "</tr></thead><tbody>",
             paste0(vapply(rows, function(r) paste0("<tr>", paste0("<td>", vapply(r, inline, ""), "</td>", collapse = ""), "</tr>"), ""), collapse = ""), "</tbody></table></div>") },
    quote = sprintf("<blockquote><p>%s</p></blockquote>", inline(paste(sub("^> ?", "", b), collapse = " "))),
    ul = paste0("<ul>", paste0("<li>", vapply(sub("^- ", "", b), inline, ""), "</li>", collapse = ""), "</ul>"),
    ol = { out <- character(); sub_open <- FALSE
      for (l in b) { if (grepl("^[0-9]+\\. ", l)) { if (sub_open) { out <- c(out, "</ul>"); sub_open <- FALSE }; if (length(out)) out <- c(out, "</li>"); out <- c(out, "<li>", inline(sub("^[0-9]+\\. ", "", l))) }
        else if (grepl("^\\s+- ", l)) { if (!sub_open) { out <- c(out, "<ul>"); sub_open <- TRUE }; out <- c(out, "<li>", inline(sub("^\\s+- ", "", l)), "</li>") }
        else stop("a numbered list has a line that is neither an item nor an indented bullet: ", l) }
      paste0("<ol>", paste(c(out, if (sub_open) "</ul>", "</li>"), collapse = ""), "</ol>") },
    p = { t <- inline(paste(b, collapse = " ")); cls <- if (grepl("^<strong>Defaults cover:", t)) ' class="defaults"' else if (grepl("^<strong>More:", t)) ' class="more"' else ""
      sprintf("<p%s>%s</p>", cls, t) },
    stop("no rule for this block: ", b[1])) }
figure_html <- function(i) { b <- blocks[[i]]; if (length(b) != 1 || !grepl("^!\\[(.*)\\]\\(([^)]+)\\)$", b)) stop("an image must be alone on its line: ", b[1])
  alt <- sub("^!\\[(.*)\\]\\(([^)]+)\\)$", "\\1", b); src <- sub("^!\\[(.*)\\]\\(([^)]+)\\)$", "\\2", b)
  if (!file.exists(file.path(here, src))) stop("missing picture: ", src)
  cap <- if (is_caption(i + 1)) sprintf("<figcaption>%s</figcaption>", inline(sub("^\\*(.*)\\*$", "\\1", blocks[[i + 1]]))) else ""
  sprintf('<figure class="%s"><img src="%s" alt="%s" loading="lazy">%s</figure>', if (grepl("\\.svg$", src)) "diagram" else "shot", src, esc(alt), cap) }

# ---- sections: the title block, then one per "## " heading ----------------------------------------------------------------------------
h2 <- which(kind == "h" & grepl("^## ", vapply(blocks, `[`, "", 1)))
if (!length(h2) || !grepl("^# ", blocks[[1]][1])) stop("the Markdown needs a '# ' title first and '## ' sections")
title <- sub("^# ", "", blocks[[1]][1])
body_of <- function(idx) { text <- character(); pics <- character(); order <- character(); skip <- 0
  for (i in idx) { if (i == skip) next
    if (kind[i] == "img") { f <- figure_html(i); pics <- c(pics, f); order <- c(order, f); if (is_caption(i + 1)) skip <- i + 1 }
    else if (kind[i] == "h") { t <- sub("^### ", "", blocks[[i]][1]); x <- sprintf('<h3 id="%s">%s</h3>', slug(t), inline(t)); text <- c(text, x); order <- c(order, x) }
    else { x <- block_html(i); text <- c(text, x); order <- c(order, x) } }
  list(text = text, pics = pics, order = order) }
lead_idx <- setdiff(seq_len(h2[1] - 1), 1); lead_idx <- lead_idx[!(kind[lead_idx] == "p" & grepl("^\\*Draft", vapply(blocks[lead_idx], `[`, "", 1)))]
lead <- body_of(lead_idx)
ends <- c(h2[-1] - 1, length(blocks)); sections <- character(); steps <- character()
for (k in seq_along(h2)) { t <- sub("^## ", "", blocks[[h2[k]]][1]); b <- body_of(if (ends[k] > h2[k]) (h2[k] + 1):ends[k] else integer())
  if (grepl("^Step [0-9]+\\. ", t)) { n <- sub("^Step ([0-9]+)\\. .*$", "\\1", t); name <- sub("^Step [0-9]+\\. ", "", t); id <- paste0("step-", n)
    steps <- c(steps, sprintf('<a href="#%s"><b>%s</b>%s</a>', id, n, esc(name)))
    sections <- c(sections, sprintf('<section class="step" id="%s"><div class="do"><h2><span class="num">%s</span>%s</h2>%s</div><div class="pics">%s</div></section>',
                                    id, n, inline(name), paste(b$text, collapse = "\n"), paste(b$pics, collapse = "\n"))) }
  else sections <- c(sections, sprintf('<section class="plain" id="%s"><h2>%s</h2>%s</section>', slug(t), inline(t), paste(b$order, collapse = "\n"))) }

# ---- the page -------------------------------------------------------------------------------------------------------------------------
css <- "
/* layout: one reading column for the introduction and the tables; each step is a card with its clicks on the left and its pictures on the right */
html{scroll-padding-top:16px}
body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.6 var(--sans)}
.wrap{max-width:1240px;margin:0 auto;padding:20px 16px 64px}
.links{display:flex;flex-wrap:wrap;gap:4px 18px;font-size:13px;margin-bottom:18px}
.links a{color:var(--ink2);text-decoration:none;border-bottom:1px solid var(--line)}
.links a:hover{color:var(--ink);border-bottom-color:var(--edge)}
.links a[aria-current]{color:var(--ink);font-weight:600;border-bottom:2px solid var(--edge)}
a:focus-visible{outline:2px solid var(--edge);outline-offset:2px}
header h1{font:700 30px/1.2 var(--sans);margin:0 0 8px;text-wrap:balance}
header p{margin:0 0 10px;color:var(--ink2);max-width:70ch}
header p.snapshot{color:var(--muted);font-size:13px}
h2{font:700 21px/1.3 var(--sans);margin:0 0 12px;text-wrap:balance}
h3{font:600 16px/1.35 var(--sans);margin:22px 0 8px}
p,li{color:var(--ink2)} strong{color:var(--ink)} a{color:var(--climate)}
ol,ul{padding-left:22px;margin:10px 0} li{margin:5px 0} li ul{margin:4px 0}
code{font:400 .88em var(--mono);background:var(--setup-t);padding:1px 4px;border-radius:3px;overflow-wrap:anywhere}
blockquote{margin:14px 0;padding:8px 14px;border-left:3px solid var(--carbon);background:var(--carbon-t);border-radius:0 6px 6px 0}
blockquote p{margin:0}
.steps{display:flex;flex-wrap:wrap;gap:8px;margin:18px 0 8px}
.steps a{display:flex;align-items:center;gap:8px;padding:5px 12px 5px 5px;border:1px solid var(--line);border-radius:999px;background:var(--surface);color:var(--ink);text-decoration:none;font-size:13px}
.steps a:hover{border-color:var(--edge)}
.steps b,.num{display:inline-grid;place-items:center;width:24px;height:24px;border-radius:50%;background:var(--land);color:var(--on);font:600 12px var(--mono)}
.num{width:32px;height:32px;font-size:15px;margin-right:12px;vertical-align:3px}
section{margin-top:28px}
section.plain,.lead{max-width:1000px}
section.plain>p,section.plain>ul,.lead>p{max-width:72ch}
section.step{display:grid;grid-template-columns:minmax(280px,380px) minmax(0,1fr);gap:28px 36px;align-items:start;background:var(--surface);border:1px solid var(--line);border-radius:10px;padding:24px}
.do{position:sticky;top:16px;min-width:0}
.do h2{display:flex;align-items:center}
.pics{display:grid;gap:22px;min-width:0}
figure{margin:0}
.lead figure,section.plain figure{margin:18px 0}
figure img{display:block;max-width:100%;height:auto;border-radius:6px}
figure.shot img{max-height:520px;width:auto;border:1px solid var(--line);background:#fff}
figure.diagram img{width:100%;border:1px solid var(--line)}
figcaption{font-size:13px;color:var(--muted);margin-top:6px;max-width:72ch}
p.defaults,p.more{font-size:13.5px;margin:10px 0;padding-top:10px;border-top:1px solid var(--line)}
p.more{border-top:0;padding-top:0}
.tbl{overflow-x:auto;margin:14px 0}
table{border-collapse:collapse;font-size:14px;min-width:min(100%,520px)}
th,td{text-align:left;vertical-align:top;padding:7px 14px 7px 0;border-bottom:1px solid var(--line);color:var(--ink2)}
th{font:600 10.5px var(--mono);letter-spacing:.08em;text-transform:uppercase;color:var(--muted)}
td:first-child{color:var(--ink);font-weight:600;white-space:nowrap}
footer{margin-top:40px;padding-top:14px;border-top:1px solid var(--line);font-size:13px;color:var(--muted)}
@media (max-width:860px){section.step{grid-template-columns:minmax(0,1fr);padding:18px}.do{position:static}td:first-child{white-space:normal}}
"
version <- sub('.*<package [^>]*version="([^"]+)".*', "\\1", paste(readLines(file.path(here, "..", "..", "package.xml"), n = 5, warn = FALSE), collapse = " "))
blueprint <- if (GUIDE == "index.html") '<a href="../blueprint/index.html">Package blueprint</a><a href="../blueprint/data.html">Data blueprint</a>' else ""
page <- paste0('<!DOCTYPE html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n',
  "<title>", esc(title), "</title>\n",
  '<meta name="claude:search" content="Quick Start guide for the lucasCore package for SyncroSim: nine picture-led steps to install the package, download the data, build a land-use and carbon model with the defaults, run its history, project it under a climate future and look at the figures. Screenshots of SyncroSim Studio with short instructions, and links to the User Guide for detail.">\n',
  '<link rel="preconnect" href="https://fonts.googleapis.com">\n<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>\n',
  '<link rel="stylesheet" href="', gf, '">\n<style>\n:root{', fonts, light, "}\n@media (prefers-color-scheme: dark){:root:not([data-theme=\"light\"]){", dark, "color-scheme:dark}}\n",
  ':root[data-theme="dark"]{', dark, "color-scheme:dark}", css, "</style>\n</head>\n<body>\n<div class=\"wrap\">\n",
  '<nav class="links" aria-label="lucasCore documentation"><a href="', if (GUIDE == "index.html") "quick-start.html" else "#", '" aria-current="page">Quick Start</a><a href="', GUIDE, '">User Guide</a>', blueprint, '<a href="', REPO, '">Source code</a></nav>\n',
  "<header><h1>", esc(title), "</h1>\n", paste(lead$text, collapse = "\n"),
  sprintf('\n<p class="snapshot">Draft, for lucasCore %s. The pictures are SyncroSim Studio on Windows, from the User Guide\'s worked example.</p>', version),
  '\n<nav class="steps" aria-label="Steps">', paste(steps, collapse = ""), "</nav></header>\n",
  '<div class="lead">', paste(lead$pics, collapse = "\n"), "</div>\n", paste(sections, collapse = "\n"),
  '\n<footer>lucasCore Quick Start. The <a href="', GUIDE, '">User Guide</a> has the detail behind every step.</footer>\n</div>\n</body>\n</html>\n')
writeLines(page, OUT, useBytes = TRUE)
cat(sprintf("quick start: %d steps, %d pictures\nhtml: %s\n", length(steps), sum(kind == "img"), OUT))
