# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"

ENV["RAILS_ENV"] = "development" # that's the log and the mailer previews that eyeball uses
ENV["GIT_CONFIG_GLOBAL"] = File::NULL

module Git
  def self.run(folder, *)
    output, status = Open3.capture2e("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", "-C", folder, *)
    status.success? ? output : raise(output)
  end

  def self.start(folder)
    run(folder, "init", "--quiet", "--initial-branch=main")
    run(folder, "config", "diff.noprefix", "true") # as some people have it
    run(folder, "add", ".")
    run(folder, "commit", "--quiet", "--allow-empty", "--message=Start")
    run(folder, "tag", "start")
  end
end

# A copy of the app in test/bookshop, with a git repository of its own.
SHOP = File.realpath(Dir.mktmpdir("eyeball"))
FileUtils.cp_r(File.join(__dir__, "bookshop", "."), SHOP)
FileUtils.mkdir_p(File.join(SHOP, "tmp"))
Git.start(SHOP)

require File.join(SHOP, "config/environment")
require "eyeball"
require "minitest/autorun"
Minitest.after_run { FileUtils.remove_entry(SHOP) }

ActiveRecord::Schema.verbose = false
ActiveRecord::Schema.define do
  create_table(:authors) do |table|
    table.string :name
    table.string :slug
  end
  create_table(:books) do |table|
    table.string :title
    table.integer :price
    table.integer :stock
    table.references :author
  end
end
ramesh = Author.create!(name: "Ramesh", slug: "ramesh")
ramesh.books.create!(title: "Rivers", price: 5, stock: 0)
ramesh.books.create!(title: "Hills", price: 20, stock: 3)

# Changes files in the shop. The next test gets it back as it was.
class ShopTest < Minitest::Test
  def teardown
    git "checkout", "--quiet", "--force", "-B", "main", "start"
    git "clean", "--quiet", "--force", "-d"
    File.write(File.join(SHOP, "log/development.log"), "")
  end

  def git(...) = Git.run(SHOP, ...)

  def change(path, from, to)
    text = File.read(File.join(SHOP, path))

    assert_includes text, from
    write path, text.sub(from, to)
  end

  def write(path, text)
    file = File.join(SHOP, path)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text)
  end

  def delete(path)
    File.delete(File.join(SHOP, path))
  end

  def look(*arguments, **)
    Rails.application.reloader.reload!
    Eyeball.look(arguments, **)
  end

  def assert_output_of_look(expected, *, **)
    assert_equal expected.chomp, look(*, **).to_s
  end
end
