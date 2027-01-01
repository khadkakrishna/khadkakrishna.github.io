# Krishna Khadka

Personal portfolio and blog: notes on data engineering, AI, and the systems I build.
Built with [Jekyll](https://jekyllrb.com/) and hosted on GitHub Pages at https://khadkakrishna.github.io.

The design follows [The Pragmatic Engineer](https://blog.pragmaticengineer.com/): a pale banner with the site title and links, a left sidebar (avatar, links, socials), and a feed of large bold titles with short excerpts. It has a light/dark toggle. Fonts are Open Sans (headings) and Merriweather (body), loaded from Google Fonts.

## Running Locally

### Prerequisites

- **Ruby 3.3** (`brew install ruby@3.3`). Ruby 4.x does not work locally: Jekyll's `serve` command
  needs the `eventmachine` gem, which does not compile on Ruby 4.1.
- **Bundler** (`gem install bundler`)

Put Ruby 3.3 first on your `PATH` in each terminal (or add this line to your shell profile):

```bash
export PATH="/opt/homebrew/opt/ruby@3.3/bin:$PATH"
```

### Setup

1. Install `eventmachine` once with the missing C header, so it compiles on recent macOS SDKs:
   ```bash
   GEM_HOME="$PWD/vendor/bundle/ruby/3.3.0" \
     gem install eventmachine -v 1.2.7 --no-document -- --with-cxxflags="-include stdint.h"
   ```

2. Install the remaining dependencies:
   ```bash
   bundle install
   ```
   Gems install into `vendor/bundle` (set in `.bundle/config`, which is committed). Avoid
   `bundle config set --local ...` in this repo: it rewrites `.bundle/config` and drops the
   `eventmachine` build flag stored there. If `bundle install` modifies that file, run
   `git checkout .bundle/config`.

3. Start the development server:
   ```bash
   bundle exec jekyll serve
   ```

   The site will be available at **http://127.0.0.1:4000/**

4. Files rebuild automatically when edited (except `_config.yml`, which needs a restart).
   Stop with `Ctrl+C`.

The `Gemfile` lists `bigdecimal`, `csv`, `base64` and `logger` because Ruby 3.4+ no longer
bundles them. They are harmless on Ruby 3.3 and on GitHub Actions.

## Project Structure

| Path | Purpose |
| --- | --- |
| `_config.yml` | Site title, description, author, social usernames, analytics ID |
| `_layouts/` | `default` (banner + sidebar + content), `home`, `page` (About, Posts, Guides, 404), `post` |
| `_includes/` | `navbar` (banner), `sidebar`, `footer`, `head`, `post-feed` (shared by Home and Posts), `read_time` |
| `_sass/styles.scss` | All site styling, including dark-mode variables |
| `_posts/` | Blog posts (`YYYY-MM-DD-title.md`) |
| `_data/books.yml` | Reading list shown on the home page |
| `_data/certifications.yml` | Certifications shown on the About page |
| `about.html` | About page: intro and work experience |
| `posts/index.html` | Paginated post archive |
| `guides/` | Guides index, topic folders, Python practice and the SQL study pages |
| `_data/guides.yml` | Order, titles, and descriptions for the guide topics |
| `_plugins/guides.rb` | Turns every `guides/<topic>/**.md` file into a page (no front matter needed) |
| `assets/theme-toggle.js` | Light/dark mode toggle (saved in `localStorage`) |

## Customization

- **Site settings**: update `_config.yml` for title, description, author, and social links.
- **Avatar**: set `avatar:` in `_config.yml` to an image path (currently a cropped copy of `img/profile.png`, shown in black and white via CSS). Put a photo in `img/` and point to it. Leave it empty to show initials.
- **Posts**: add a file to `_posts/` named `YYYY-MM-DD-title.md` with front matter:
  ```yaml
  ---
  layout: post
  title: "Post title"
  subtitle: "One-line summary shown in post lists"
  date: 2026-01-01 10:00:00 +0530
  tags: python data
  ---
  ```
- **Books and certifications**: edit `_data/books.yml` and `_data/certifications.yml`.
- **Styling**: edit `_sass/styles.scss`. Colors, text width and dark mode are CSS variables at the top of the file.
- **Guides**: see [Guides](#guides) below.
- **Python MCQs** are in `guides/python/all-mcqs-python.md`.
- **SQL** has its own [study hub](/guides/sql/) under `guides/sql/`. Edit the practice tables, ordered lessons and expected results in `_data/sql/tutorial.yml`. The concepts page and downloadable `practice.sql` workbook share these queries. Keep each lesson number stable for incoming links.
- **SQL practice** uses `_data/sql/mcqs.json` for questions and topic order. The reference and quiz cards share `_data/sql/concepts.json`, keyed by topic ID. Each optional `lesson` links back to a worked example. Preview with `bundle exec jekyll serve`.

## Guides

Each folder under `guides/` is a topic, and every `.md` file inside it becomes a page automatically.

- **Add a guide:** drop a Markdown file into a topic folder. The first `# Heading` becomes the page title, and a first blockquote (`> **TLDR:** ...`) becomes the summary shown in listings.
- **Add a topic:** create a new folder under `guides/`. It appears at the end of the guides index until you add it to `_data/guides.yml`, where you set its title, description, label and position.
- **Ordering:** study-plan and README files come first, then files sort by the numbers in their names (`week-2` before `week-10`, `01-` before `02-`). Sub-folders become collapsible groups. Their titles can be set under `groups:` in `_data/guides.yml`.
- **Links between guides:** relative links like `[Module 1](modules/01-spark-fundamentals.md)` are rewritten to the right page.
- **Diagrams:** fenced `mermaid` code blocks are drawn as diagrams in the browser (Mermaid is loaded from the jsDelivr CDN, and the source stays visible as text if it can't load).
- **Code samples:** `{{ }}` and `{% %}` inside guides are safe, because Liquid is turned off for guide pages.
- **The raw `.md` files are not published.** Only the rendered pages are.

## Deployment

Pushing to `master` or `main` runs the [GitHub Pages workflow](.github/workflows/deploy-pages.yml). It builds the site with Jekyll and deploys the result to GitHub Pages.

## License

MIT
