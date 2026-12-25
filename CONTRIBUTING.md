# Contributing

```
bundle install
bundle exec rake
```

That runs the tests and RuboCop. To test with another version of Rails:

```
RAILS="~> 7.1.0" SQLITE="~> 1.7" bundle update rails sqlite3
RAILS="~> 7.1.0" SQLITE="~> 1.7" bundle exec rake test
```

To try your version in an app of yours, without changing that app:

```
cd ~/code/your_app
~/code/eyeball/exe/eyeball
```

## Something looks wrong?

A page is missing, or it's listed but doesn't show your change? Please open an issue with the line of code that connects the
page and the change, such as `render partial: "bills/#{kind}"`. Most fixes start as one line in `test/code_test.rb`.

## Where things are

| | |
|---|---|
| `changes.rb` | what git says has changed |
| `code.rb` | reads Ruby and templates, and lists what they render, call and translate |
| `page.rb` | follows that from an action to all code it uses, with the conditions on the way |
| `pages.rb` | all pages of the app |
| `part.rb`, `texts.rb`, `assets.rb` | split a changed file into methods, texts, selectors and so on, and say how to recognize them |
| `report.rb` | brings the two together and picks the fewest pages |
| `log.rb`, `address.rb` | find a link that works |
| `output.rb` | what you see |
| `sources.rb`, `views.rb` | read each file once |

The tests change files in `test/bookshop`, a small Rails app, and look at what comes out. `truth_test.rb` opens all pages of
that app and compares what Rails renders with what `eyeball` expects.

## Release a version

Change `lib/eyeball/version.rb` and `CHANGELOG.md`, commit, then push a tag:

```
git tag v0.2.0
git push origin main v0.2.0
```

GitHub runs the tests and publishes the gem.
