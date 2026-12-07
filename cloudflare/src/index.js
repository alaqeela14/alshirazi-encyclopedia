const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Cache-Control": "no-store",
};
function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json; charset=utf-8" } });
}
function normalizeArabic(value) {
  return value.normalize("NFC").replace(/[\u064B-\u065F\u0670\u0640]/g, "")
    .replace(/[إأآٱ]/g, "ا").replace(/ى/g, "ي").replace(/ة/g, "ه")
    .replace(/\s+/g, " ").trim().toLowerCase();
}
function ftsExpression(query, phrase) {
  if (phrase) return '"' + query.replace(/"/g, '""') + '"';
  return query.split(/\s+/).filter(Boolean).map((term) => '"' + term.replace(/"/g, '""') + '"').join(" AND ");
}
export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    const url = new URL(request.url);
    if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405);
    if (url.pathname === "/health") {
      try {
        const row = await env.FIQH_DB.prepare("SELECT COUNT(*) AS count FROM books").first();
        return json({ status: "ok", indexedBooks: row?.count ?? 0 });
      } catch (error) { return json({ status: "not_ready", error: String(error) }, 503); }
    }
    if (url.pathname === "/api/search") {
      const query = normalizeArabic(url.searchParams.get("q") || "");
      if (!query || query.length > 160) return json({ error: "invalid_query" }, 400);
      const phrase = url.searchParams.get("type") === "phrase";
      const limit = Math.min(Math.max(Number(url.searchParams.get("limit") || 50), 1), 100);
      const volumeText = url.searchParams.get("volumes");
      let volumes = [];
      if (volumeText) {
        volumes = [...new Set(volumeText.split(",").map(Number))];
        if (volumes.length > 121 || volumes.some((n) => !Number.isInteger(n) || n < 1 || n > 121))
          return json({ error: "invalid_volumes" }, 400);
      }
      const filters = ["search_fts MATCH ?"];
      const binds = [ftsExpression(query, phrase)];
      if (volumes.length) {
        filters.push("s.book_id IN (" + volumes.map(() => "?").join(",") + ")");
        binds.push(...volumes);
      }
      binds.push(limit);
      try {
        const sql = "SELECT s.book_id AS bookId, b.title, b.epub_file AS epubFile, " +
          "s.page_number AS pageNumber, s.text AS fullText, s.normalized AS normalized " +
          "FROM search_fts JOIN search_index s ON s.id = search_fts.rowid " +
          "JOIN books b ON b.book_id = s.book_id WHERE " + filters.join(" AND ") +
          " ORDER BY bm25(search_fts), s.book_id, s.page_number LIMIT ?";
        const result = await env.FIQH_DB.prepare(sql).bind(...binds).all();
        const terms = phrase ? [query] : query.split(/\s+/).filter(Boolean);
        const items = (result.results || []).map((row) => {
          const text = row.fullText || "", normalized = row.normalized || "";
          let pos = -1;
          const matchedTerms = [];
          for (const term of terms) {
            const found = normalized.indexOf(term);
            if (found >= 0) { matchedTerms.push(term); if (pos < 0 || found < pos) pos = found; }
          }
          const start = Math.max(0, (pos < 0 ? 0 : pos) - 65);
          const excerpt = (start > 0 ? "…" : "") + text.slice(start, start + 190) +
            (start + 190 < text.length ? "…" : "");
          return { bookId: row.bookId, title: row.title, epubFile: row.epubFile,
            pageNumber: row.pageNumber, excerpt, matchedTerms };
        });
        return json({ query, count: items.length, items });
      } catch (error) { return json({ error: "search_failed", detail: String(error) }, 503); }
    }
    const match = url.pathname.match(/^\/api\/offline\/([1-9]|[1-9]\d|1[01]\d|12[01])$/);
    if (match) {
      const volume = Number(match[1]);
      const object = await env.FIQH_OFFLINE.get("volumes/Alfiqh_" + volume + ".sqlite.gz");
      if (!object) return json({ error: "volume_not_available", volume }, 404);
      const headers = new Headers(cors);
      headers.set("Content-Type", "application/gzip");
      headers.set("Content-Disposition", 'attachment; filename="Alfiqh_' + volume + '.sqlite.gz"');
      headers.set("ETag", object.httpEtag);
      headers.set("Cache-Control", "public, max-age=86400");
      return new Response(object.body, { headers });
    }
    return json({ error: "not_found" }, 404);
  },
};
