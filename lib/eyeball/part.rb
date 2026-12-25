# frozen_string_literal: true

module Eyeball
  # One part of the app that changed: a template, a method, a text.
  class Part
    # +file+ is the name to print and +name+ says which part of it, if not all. +view+ is set for templates.
    # +needs+ are blocks that get a piece of code (see Page) and return the conditions for the part to show, or nil if
    # it has nothing to do with that piece. A page shows the part if each of the blocks finds something there. In a +loose+
    # part, blocks that find nothing on any page don't count.
    attr_reader :file, :name, :view, :needs, :loose

    def initialize(file, name = nil, view: nil, needs: nil, loose: false, &need)
      @file = file
      @name = name
      @view = view
      @needs = needs || [need]
      @loose = loose
    end
  end

  # Splits a changed file into its parts. A file that has nothing to do with pages has none.
  class Parts
    # Rails calls the methods in these folders itself, such as "render?" in a component.
    CALLED_BY_RAILS = %r{(\A|/)(controllers|helpers|components|mailers|views)/}

    def initialize(root, sources)
      @root = root.to_s
      @sources = sources
      @assets = Assets.new(@root, sources)
    end

    def of(change)
      path = change.path || change.old_path
      case path
      when %r{(\A|/)config/locales/.+\.ya?ml\z} then texts(change, path)
      when %r{\Apublic/.+\.html\z} then [Part.new(path) { |piece| [] if piece == [:public, path] }]
      when /\.rb\z/ then methods(change, path)
      when Assets::SCRIPT then [script(path)]
      when Assets::STYLE then change.path ? styles(change) : []
      when Assets::IMAGE then [words(path, [@assets.image(path)]), *@assets.selectors_with(path).map { |selector, patterns| words(path, patterns, selector) }]
      when %r{(\A|/)app/(views|components)/} then @sources.template?(path) ? [template(change, path)] : []
      else []
      end
    end

    private

    # app/models/admin/user.rb is "admin/user.rb" for people.
    def label(path)
      path[%r{\Aapp/(?:assets/)?[^/]+/(.+)}, 1] || File.basename(path)
    end

    def template(change, path)
      view = Views.label(path[%r{app/(?:views|components)/(.+)}, 1])
      return missing(view, view[/\A[^.]+/], "deleted, but still rendered") unless change.path

      file = File.join(@root, path)
      inside = change.old_path ? @sources.code(file).conditions_at(change.lines) : []
      Part.new(view, view: view) { |piece| inside if piece == [file, nil] }
    end

    def missing(file, view, note)
      Part.new(file, note) { |piece| [] if piece == [:missing, view] }
    end

    def methods(change, path)
      file = File.join(@root, path)
      now = change.path ? @sources.ruby(file) : RubyFile.new("")
      now.difference(RubyFile.new(change.before.to_s)).map do |name|
        next Part.new(label(path)) { |piece| [] if piece.first == file } if name == :rest
        next method(path, file, name) if now.methods.key?(name)

        # Deleted. If there is another one with that name, it was moved or never missed.
        elsewhere = @sources.method?(name)
        Part.new(label(path), "#{name} is deleted, but still called") do |piece|
          code(piece)&.references(:call)&.find { |call| call.name == name }&.conditions unless elsewhere
        end
      end
    end

    # Calls on other objects go by the names: bill.late_fee, @bill.late_fee and Bill.late_fee are taken for late_fee in
    # models/bill.rb. For a class that a page mentions, the name of the method is enough.
    def method(path, file, name)
      owners = path.delete_suffix(".rb").split("/").drop(2).map { |owner| owner.sub(/_(decorator|presenter)\z/, "") }
      used = lambda do |piece, _|
        next [] if [[file, name], [file, nil]].include?(piece)

        code(piece)&.messages(name)&.find { |message| message.name.drop(1).any? { |receiver| receiver.singularize.end_with?(*owners) } }&.conditions
      end
      called = ->(piece, _) { [] if piece == [file, name] || code(piece)&.calls?(name) }
      Part.new(label(path), name, needs: path.match?(CALLED_BY_RAILS) || name == "initialize" ? [used] : [used, called])
    end

    def texts(change, path)
      texts = Texts.new(@sources, change.before, change.path && @sources.text(File.join(@root, path)))
      texts.keys.map { |key| Part.new(File.basename(path), key) { |piece, scope| texts.conditions(key, piece, scope) } }
    end

    def styles(change)
      css = @sources.text(File.join(@root, change.path))
      @assets.selectors(css, change.old_path && change.lines).map { |selector, patterns| words(change.path, patterns, selector) }
    end

    # For pages that use the script by a name, and for React pages that are this script or import it.
    def script(path)
      scripts = @assets.users(path)
      files = scripts.map { |script| File.join(@root, script) }
      pattern = @assets.script(scripts)
      Part.new(label(path)) { |piece| [] if files.include?(piece.first) || (@sources.code?(piece) && @sources.text(*piece).match?(pattern)) }
    end

    # For pages that have all of these words somewhere in their templates and helpers. If no page has the "open" in
    # ".menu.open", a script adds it.
    def words(path, patterns, name = nil)
      needs = patterns.map { |pattern| ->(piece, _) { [] if @sources.code?(piece) && @sources.text(*piece).match?(pattern) } }
      Part.new(label(path), name, needs: needs, loose: true)
    end

    def code(piece)
      @sources.code(*piece) if @sources.code?(piece)
    end
  end
end
