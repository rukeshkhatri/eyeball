# frozen_string_literal: true

require_relative "test_helper"

# Runs the real command.
class CommandTest < ShopTest
  EXECUTABLE = File.expand_path("../exe/eyeball", __dir__)

  def test_the_command
    change "app/views/books/_form.html.erb", "text_field", "text_area"

    assert_equal [<<~TEXT, 0], run_command("bin/rails", "eyeball")
      2 pages use what changed since the last commit. Look at this one, --all lists the rest:

        http://localhost:3000/books/new
          books/_form
    TEXT
  end

  def test_options
    change "app/views/books/_form.html.erb", "text_field", "text_area"
    write "browser/open", "#!/bin/sh\necho \"opened $1\"\n"
    FileUtils.chmod("+x", File.join(SHOP, "browser/open"))
    FileUtils.cp(File.join(SHOP, "browser/open"), File.join(SHOP, "browser/xdg-open"))

    assert_equal [<<~TEXT, 0], run_command(EXECUTABLE, "app/views/books/_form.html.erb", "--open", "--url=http://shop.test", "PATH" => "#{SHOP}/browser:#{ENV.fetch("PATH")}")
      2 pages use app/views/books/_form.html.erb:

        http://shop.test/books/new
          books/_form

        http://shop.test/books/1/edit
          books/_form
      opened http://shop.test/books/new
      opened http://shop.test/books/1/edit
    TEXT
  end

  def test_errors
    assert_equal ["eyeball: there is no file, branch or commit nothing\n", 1], run_command("bin/rails", "eyeball", "nothing")
  end

  private

  def run_command(*command, **environment)
    output, status = Open3.capture2e(environment, *command, chdir: SHOP)
    [output, status.exitstatus]
  end
end
