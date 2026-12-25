# frozen_string_literal: true

require_relative "test_helper"

class ChangesTest < Minitest::Test
  def setup
    @folder = File.realpath(Dir.mktmpdir("eyeball"))
    write "a.rb", "1\n2\n3\n4\n5\n6\n"
    write "folder/b.rb", "b\n" * 9
    write "folder/c.rb", "c\n"
    Git.start(@folder)
  end

  def teardown
    FileUtils.remove_entry(@folder)
  end

  def test_what_is_not_committed_yet
    write "a.rb", "1\n2\nthree\n4\n5\nsix\nseven\n"
    write "new file.rb", "new"
    write "नयाँ.rb", "new"
    File.delete(File.join(@folder, "folder/c.rb"))

    changes = look

    assert_equal "what changed since the last commit", changes.to_s
    assert_equal [["a.rb", "a.rb"], [nil, "folder/c.rb"], ["new file.rb", nil], ["नयाँ.rb", nil]], names(changes)
    assert_equal [3, 6, 7], changes.to_a.first.lines
    assert_equal "1\n2\n3\n4\n5\n6\n", changes.to_a.first.before
  end

  def test_what_was_in_the_files
    write "empty.rb", ""
    write "no newline.rb", "a\nb"
    write "image.png", "\x89PNG\r\n\0\n\n"
    commit
    ["empty.rb", "no newline.rb", "image.png"].each { |path| write path, "changed" }
    write "new.rb", "new"
    git "add", "."

    assert_equal({ "empty.rb" => "", "image.png" => "\x89PNG\r\n\0\n\n", "new.rb" => nil, "no newline.rb" => "a\nb" }, look.to_a.to_h { |change| [change.path, change.before] })
  end

  def test_the_last_commit
    write "a.rb", "one"
    commit

    assert_equal ["what changed in the last commit", [["a.rb", "a.rb"]]], [look.to_s, names(look)]
  end

  def test_the_first_commit
    assert_equal ["what changed in the last commit", [["a.rb", nil], ["folder/b.rb", nil], ["folder/c.rb", nil]]], [look.to_s, names(look)]
  end

  def test_a_branch
    git "checkout", "--quiet", "-b", "feature"
    git "mv", "folder/b.rb", "folder/d.rb"
    commit
    git "checkout", "--quiet", "main"
    write "a.rb", "on main"
    commit
    git "checkout", "--quiet", "feature"
    write "folder/c.rb", "changed"

    assert_equal ["what changed since main", [["folder/c.rb", "folder/c.rb"], ["folder/d.rb", "folder/b.rb"]]], [look.to_s, names(look)]
  end

  def test_what_is_not_pushed_yet
    git "update-ref", "refs/remotes/origin/main", "HEAD"
    write "a.rb", "one"
    commit
    write "folder/c.rb", "changed"

    assert_equal ["what changed since origin/main", [["a.rb", "a.rb"], ["folder/c.rb", "folder/c.rb"]]], [look.to_s, names(look)]
  end

  def test_a_commit
    2.times do |number|
      write "a.rb", number.to_s
      commit
    end

    assert_equal ["what changed since HEAD~2", [["a.rb", "a.rb"]]], [look("HEAD~2").to_s, names(look("HEAD~2"))]
  end

  def test_files_and_folders
    write "folder/new.rb", "new"

    assert_equal ["folder", [["folder/b.rb", nil], ["folder/c.rb", nil], ["folder/new.rb", nil]]], [look("folder").to_s, names(look("folder")).sort]
    assert_equal ["a.rb, folder/b.rb", [["a.rb", nil], ["folder/b.rb", nil]]], [look("a.rb", "folder/b.rb").to_s, names(look("a.rb", "folder/b.rb"))]
    assert_equal [["a.rb", nil]], names(look(File.join(@folder, "a.rb")))
  end

  def test_an_app_in_a_folder_of_the_repository
    write "a.rb", "one"
    write "folder/b.rb", "changed"
    write "folder/new.rb", "new"

    changes = Eyeball::Changes.new(File.join(@folder, "folder"))

    assert_equal [["b.rb", "b.rb"], ["new.rb", nil]], names(changes)
    assert_equal [1], changes.to_a.first.lines
    assert_equal "b\n" * 9, changes.to_a.first.before
  end

  def test_errors
    assert_equal "there is no file, branch or commit nothing", assert_raises(Eyeball::Error) { look("nothing") }.message
    assert_equal "there is no file nothing.rb", assert_raises(Eyeball::Error) { look("a.rb", "nothing.rb") }.message
    Dir.mktmpdir { |folder| assert_equal "there is no git commit here to compare with", assert_raises(Eyeball::Error) { Eyeball::Changes.new(folder) }.message }
  end

  private

  def look(*arguments) = Eyeball::Changes.new(@folder, arguments)
  def names(changes) = changes.to_a.map { |change| [change.path, change.old_path] }
  def git(...) = Git.run(@folder, ...)

  def commit
    git "add", "."
    git "commit", "--quiet", "--message=Change"
  end

  def write(path, text)
    file = File.join(@folder, path)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text)
  end
end
