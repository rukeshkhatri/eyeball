# frozen_string_literal: true

require "bundler/gem_tasks"
require "minitest/test_task"
require "rubocop/rake_task"

Minitest::TestTask.create do |task|
  task.test_globs = ["test/*_test.rb"]
  task.warning = false
end
RuboCop::RakeTask.new

task default: %i[test rubocop]
