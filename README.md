# ozen site

Landing page for [ozen](https://ozenhq.com), the free private meeting copilot for macOS and Windows.
Plain static HTML in `public/`,
no build step. Preview with `npx serve public`.

- Download links (in `download/`) point at the `ozen-latest` DMG and Windows zip in R2,
  uploaded by ozen's `release.yml` on every `v*` tag.
- `public/install.ps1` is the Windows installer and updater (`irm https://ozenhq.com/install.ps1 | iex`);
  `public/_headers` serves it as text. [windows-installer.yml](.github/workflows/windows-installer.yml)
  runs it on Windows against the released zip, on each change and weekly.
- Deploys to the `ozen-site` Cloudflare Worker (static assets, `wrangler.jsonc`) on every push to `main`; pull requests get a preview URL.
  See [.github/workflows/deploy.yml](.github/workflows/deploy.yml).
- `download/` owns the download and install steps, one section per platform; the docs install page links here.
- Product copy mirrors the [docs](https://github.com/ozenhq/docs) home page.
