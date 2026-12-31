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
| `guides/` | Guides index and the standalone SQL study guide |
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
- **Guides**: add an entry to `guides/index.html`. `guides/sql-study-guide.html` is a self-contained page that is not processed by Jekyll, so its colors and fonts are copied from `_sass/styles.scss`. If you change the site palette, update the `:root` and `body.light` variables at the top of that file too.

## Deployment

Pushing to `master` deploys to GitHub Pages through the workflows in `.github/workflows/`.

## License

MIT
