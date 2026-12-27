# Cloudflare rules for AI agents

**Status: live since 2026-12-27.** These rules live only in the Cloudflare
dashboard (zone `causey.app`, Pro plan). Change them there and here together.

Every `/` page needs a Markdown twin, redirect stubs (`/sign-up/`, old post URLs)
included: without one, a Markdown request is a 404 and rule 2 links to a 404.

## 1. URL rewrite: serve the Markdown twin

Rules > Overview > URL Rewrite Rules. Rule "Markdown for agents (Accept: text/markdown -> index.md)".

Filter:

```txt
http.host eq "www.causey.app"
and ends_with(http.request.uri.path, "/")
and any(lower(http.request.headers["accept"][*])[*] contains "text/markdown")
and not any(lower(http.request.headers["accept"][*])[*] contains "text/markdown;q=0")
and not any(lower(http.request.headers["accept"][*])[*] contains "text/markdown; q=0")
```

Path > Rewrite to > Dynamic (leave the query on Preserve):

```txt
concat(http.request.uri.path, "index.md")
```

Every weight below 1 starts with `0`, so `q=0` covers `q=0`, `q=0.5` and `q=0.9`.

| `Accept` | Gets |
| --- | --- |
| `text/markdown` | Markdown |
| `text/markdown, text/html, */*` (Claude Code) | Markdown |
| `text/html, text/markdown;q=0.5` | HTML |
| `text/markdown;q=0` | HTML |
| `image/png`, `*/*`, browsers | HTML |

Known ceiling: weights are not compared, so `text/markdown;q=0.9, text/html;q=0.8`
gets HTML although it prefers Markdown. Comparing them needs a Snippet or Worker.

## 2. Response headers on HTML pages

Rules > Overview > Response Header Transform Rules. Rule "Agent headers on
www HTML pages".

Filter:

```txt
http.host eq "www.causey.app"
and http.response.code eq 200
and ends_with(http.request.uri.path, "/")
```

| Operation | Header | Value |
| --- | --- | --- |
| Add dynamic | `Link` | expression below |
| Add static | `Vary` | `Accept` |

```txt
concat("<", http.request.uri.path, "index.md>; rel=\"alternate\"; type=\"text/markdown\", </llms.txt>; rel=\"describedby\"; type=\"text/plain\"")
```

## 3. Response headers on Markdown pages

Rule "Agent headers on www Markdown twins".

Filter:

```txt
http.host eq "www.causey.app"
and http.response.code eq 200
and ends_with(http.request.uri.path, "/index.md")
```

| Operation | Header | Value |
| --- | --- | --- |
| Add dynamic | `Link` | expression below |
| Add static | `Vary` | `Accept` |

```txt
concat("<https://www.causey.app", substring(http.request.uri.path, 0, -8), ">; rel=\"canonical\"")
```

`-8` drops `index.md`.

## Why they are written this way

- **`http.request.uri.path`, not `raw.`** In the response phase the plain field
  holds the rewritten path: after a URL rewrite, `http.request.uri.*` "will have a
  different value in phases after the `http_request_transform` phase"
  ([rules][rules]). So `/pricing/` negotiated to Markdown and a direct
  `/pricing/index.md` both read `/pricing/index.md`, and rule 3 covers both. The
  `raw.` field keeps the visitor's path, so with it a negotiated Markdown response
  would match rule 2.
- **Add, not Set.** Set replaces every header of that name; Add appends
  ([response headers][resp]). GitHub Pages already sends `Vary: Accept-Encoding`,
  which Set would drop. Two `Vary` lines mean the same as one joined line.
- **The help PDF rule is unaffected.** "Canonical Link header for www help PDFs"
  matches `/uploads/help/*.pdf`; no path matches both it and these rules.
- **No content-type test.** The path already tells HTML from Markdown.
- **No regex.** `matches` needs Business ([operators][ops]).

## Edge cache

HTML and Markdown don't mix in the edge cache, because the rewrite happens before
the lookup:

- URL rewrites run "immediately as it enters the Cloudflare edge", so later
  products see the new URL ([blog][blog]).
- The default cache key includes the "Full URL" ([cache keys][keys]).
- No doc says outright that the key uses the rewritten path, but the live site
  shows it. On 2026-12-26, `/pricing/` with `Accept: text/markdown` was a `HIT` with
  the same `x-github-request-id` as `/pricing/index.md`, while the HTML `/pricing/`
  had another.

`Vary: Accept` is for browsers and other caches. "By default, Cloudflare does not
consider vary values in caching decisions" ([cache-control][cc]), so leave the
Cache Rules Vary setting off. No purge is needed: these headers are added to
cached responses too.

## Check it

```sh
U=https://www.causey.app/pricing/
h() { curl -s -o /dev/null -D - "$@" | grep -iE '^(HTTP|content-type|vary|link|cf-cache-status)'; }

h $U                                                    # text/html, Vary: Accept, Link alternate + describedby
h -H 'Accept: text/markdown' $U                         # text/markdown, Vary: Accept, Link canonical to /pricing/
h -H 'Accept: text/markdown, text/html, */*' $U         # text/markdown
h -H 'Accept: text/html, text/markdown;q=0.5' $U        # text/html
h -H 'Accept: text/markdown;q=0' $U                     # text/html
h -H 'Accept: text/markdown; q=0' $U                    # text/html
h -H 'Accept: image/png' $U                             # text/html
h ${U}index.md                                          # text/markdown, Link canonical to /pricing/
h -H 'Accept: text/markdown' https://www.causey.app/    # text/markdown, Link canonical to /
h -H 'Accept: text/markdown' https://www.causey.app/sign-up/  # 200 text/markdown, "This page has moved"
h https://www.causey.app/no-such-page/                  # 404, no Link
h https://www.causey.app/uploads/help/cape-plan-worksheet.pdf  # Link canonical as before, no Vary: Accept
```

Every 200 should still list `Vary: Accept-Encoding` too. Then run the
[Agent Visibility Check](https://evilmartians.com/products/agent-visibility-check).

[rules]: https://developers.cloudflare.com/ruleset-engine/about/rules/#field-values-during-rule-evaluation
[resp]: https://developers.cloudflare.com/rules/transform/response-header-modification/
[ops]: https://developers.cloudflare.com/ruleset-engine/rules-language/operators/
[blog]: https://blog.cloudflare.com/introducing-transform-rules-with-url-rewriting-at-the-edge/
[keys]: https://developers.cloudflare.com/cache/how-to/cache-keys/
[cc]: https://developers.cloudflare.com/cache/concepts/cache-control/
