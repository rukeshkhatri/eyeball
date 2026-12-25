# eyeball

**You changed a partial, a helper or a text in your Rails app. Which pages do you have to look at now?**

```
$ bin/rails eyeball

6 pages use what changed since main. Look at these 3, --all lists the rest:

  http://localhost:3000/books
    books_helper.rb: stock_label
    books/_book
    en.yml: books.index.title

  http://localhost:3000/books/new
    shared/_errors  (if book.errors.any?)

  after POST /books
    en.yml: books.create.saved  (if @book.save)

No page found for app/models/book.rb
```

It picks as few pages as possible, and says what to look at on each one. The links can be clicked right away: a page you
have opened before comes from your development log, any other gets a real record from your database.

## Install

```
bundle add eyeball --group development --require false
```

Or try it first without touching your app: `gem install eyeball`, then run `eyeball` in the app's folder.

You need Ruby 3.2 and Rails 7.1, or newer.

## Use

```
bin/rails eyeball                     # what changed since your branch left main
bin/rails eyeball HEAD~3              # since a commit, a tag or another branch
bin/rails eyeball app/views/shared    # all pages that use a file or a folder
```

On the main branch it takes what isn't committed or pushed yet, or else the last commit.

| Option | |
|---|---|
| `--all` | list every page, not only the fewest that show all changes |
| `--open` | open the links in the browser |
| `--url https://shop.test` | where the app runs, if it can't find out itself |

### With Claude Code, Cursor and others

Add a line to your `CLAUDE.md` or `AGENTS.md`, and you get the links after each task:

```
After changing what a page shows, run `bin/rails eyeball` and end your answer with its links.
```

## What it follows

- templates, partials, layouts, in ERB, Haml, Slim, Jbuilder or anything else Rails can render
- methods of helpers and controllers, callbacks, components, mailer previews
- texts in `config/locales`, by key
- stylesheets, by the classes, ids and elements in the changed rules
- Stimulus controllers, React, Vue and Svelte components, the pages of Inertia, and the scripts they import
- images, also those in a stylesheet
- methods of models, by name: `book.cheap?` stands for `cheap?` in `models/book.rb`

It also tells you when you deleted a partial or a helper that is still used.

## How good is it?

I ran it on 178 recent commits of five open-source Rails apps (Lobsters, Campfire, Fizzy, DocuSeal and Sure), each time as if I
had just made that commit. This is how many of the changed files it found a page for:

| | |
|---|---|
| views | 166 of 168 |
| controllers | 112 of 114 |
| helpers and components | 25 of 25 |
| scripts | 64 of 65 |
| stylesheets and images | 17 of 17 |
| mailers | 9 of 11 |
| texts | 11 of 17 |
| models | 93 of 235 |

Models are the weak spot, because a page often reaches them only through other methods. But 4 in 10 of the missing ones belong to
imports and background jobs, which no page shows. The missing texts are validation messages and texts of such jobs.

For 101 of 125 commits that changed a page, three links or fewer were enough to see everything.

Are these the right pages? I opened all pages of Lobsters. Rails rendered 224 templates there, and `eyeball` had expected 222
of them.

It takes 1 to 3 seconds in an app with 100 pages, and 8 seconds in one with 400.

## Limits

- Models go by name: `cheap?` in `models/book.rb` is on a page that calls `book.cheap?`, but what `cheap?` itself calls in the
  model isn't followed.
- `render partial: "books/#{kind}"` counts for all partials in `books/`. You see it by the note `(depends on kind)`.
- A mail needs a preview.
- What jobs and models render or translate isn't followed, nor are API controllers and the pages of other gems, like Sidekiq's
  dashboard.
- A link can still ask you to log in, or show a book without the thing you changed. Open a better one once, and you get that
  the next time.

## How it works

It loads your app like `bin/rails routes` does. From each route it goes to the action, its callbacks, layout and template, and
from there to everything they render, call and translate. Then it splits what git says has changed into methods, templates,
texts and selectors, and looks up where these are used.

It never runs an action and never writes to your database. It reads a few records for the links, and nothing leaves your
computer.

## License

[MIT](LICENSE.txt)
