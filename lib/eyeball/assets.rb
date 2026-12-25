# frozen_string_literal: true

module Eyeball
  # Scripts, stylesheets and images aren't called like Ruby code. A page only has a word for them somewhere: a class name,
  # data-controller="toggle", image_tag("logo.svg"), react_component("BillList"). This finds that word.
  class Assets
    SCRIPT = /\.([cm]?[jt]sx?|vue|svelte)\z/
    STYLE = /\.(css|scss|sass|less)\z/
    IMAGE = /\.(svg|png|jpe?g|gif|webp|avif|ico)\z/
    IMPORT = %r{(?:\bfrom|\bimport|\brequire\()\s*\(?\s*(?:/\*.*?\*/\s*)?["']([^"']+)["']}m

    STIMULUS = %r{(?:/controllers|\Aapp/components)/(.+)_controller\.\w+\z}

    # A class or an id in a selector.
    NAME = /([.#])(-?[a-zA-Z_][\w-]*)/

    def initialize(root, sources)
      @root = root
      @sources = sources
    end

    # The script and all that import it, directly or through others.
    def users(path)
      found = [path]
      found.each { |file| found.concat(importers(file.sub(SCRIPT, "").delete_suffix("/index")) - found) }
    end

    # A pattern for the code that uses a script or one of its +users+. If there is no such code, it's used where they are
    # loaded, with javascript_include_tag("application"). Only a Stimulus controller does nothing there.
    def script(users)
      words = users.flat_map { |user| words(user) }.uniq
      words = users.flat_map { |user| loaders(user) }.uniq unless users.first.match?(STIMULUS) || words.any? { |word| code.any? { |text| text.match?(word) } }
      Regexp.union(words)
    end

    def image(path)
      /(?<![\w-])#{Regexp.escape(path[%r{images/(.+)}, 1] || File.basename(path))}/
    end

    # The selectors of the rules with this image in a stylesheet, as in selectors.
    def selectors_with(image)
      name = image(image)
      Dir["#{@root}/app/**/*.{css,scss,sass,less}"].grep_v(%r{/builds/}).each_with_object({}) do |file, found|
        css = @sources.text(file)
        lines = css.each_line.with_index(1).filter_map { |line, number| number if line.match?(name) }
        found.merge!(selectors(css, lines)) if lines.any?
      end
    end

    # The selectors that changed, as { ".bill .total" => [pattern for "bill", pattern for "total"] }.
    def selectors(css, lines)
      rules = rules(css)
      changed = lines ? lines.filter_map { |line| rules.select { |first, last, _| line.between?(first, last) }.max_by(&:first) } : rules
      changed.uniq.flat_map(&:last).uniq.to_h { |selector| [selector, patterns(selector)] }
    end

    private

    # The templates and Ruby files that can use a script.
    def code
      @code ||= Dir["#{@root}/app/{views,components,controllers,helpers}/**/*.*"].grep_v(SCRIPT).grep_v(STYLE).grep_v(IMAGE).map { |file| @sources.text(file) }
    end

    def words(path)
      *folders, name = path.sub(SCRIPT, "").delete_suffix("/index").split("/")
      words = []
      if (controller = path[STIMULUS, 1])
        identifier = controller.gsub("/", "--").tr("_", "-")
        words << /(?<![\w-])#{identifier}#|controller["']?\s*(?:=>?|:)\s*["'][^"']*(?<![\w-])#{identifier}(?![\w-])/
      end
      words << /<#{name.tr("_", "-")}[\s>]/ if name.match?(/\w[-_]\w/)
      # "BillList" or "bills/BillList" for components/bills/BillList.jsx
      words << /["']#{folders.reduce("") { |before, folder| "(?:#{before}#{Regexp.escape(folder)}/)?" }}#{Regexp.escape(name)}["']/ if name.match?(/\A[A-Z]/)
      words
    end

    def loaders(path)
      base = File.basename(path).sub(SCRIPT, "")
      loaders = [%r{(?:java|type)script\w*_tags?\b.*["'](?:[\w/]+/)?#{Regexp.escape(base)}(?:\.\w+)?["']}]
      base == "application" ? [*loaders, /javascript_importmap_tags/] : loaders
    end

    def importers(name)
      imports.filter_map { |file, names| file if names.any? { |import| name == import || name.end_with?("/#{import}") } }
    end

    # What each script imports, without the extension: a path from the root, or the end of one.
    def imports
      @imports ||= Dir.glob("app/{javascript,frontend,components,assets/javascripts}/**/*", base: @root).grep(SCRIPT).to_h do |file|
        names = @sources.text(File.join(@root, file)).scan(IMPORT).flatten.map do |name|
          name = File.expand_path(name, "/#{File.dirname(file)}").delete_prefix("/") if name.start_with?(".")
          name.sub(%r{\A[@~]/}, "").sub(SCRIPT, "").delete_suffix("/index")
        end
        [file, names]
      end
    end

    # The classes and ids in a selector, or its last element if it has none. ":root", "*" and "::selection" are on every page.
    def patterns(selector)
      names = selector.scan(NAME).uniq.map { |mark, name| mark == "." ? class_name(name) : /\bid\W+#{name}\b|##{name}\b/ }
      return names if names.any?

      element = selector.gsub(/\[[^\]]*\]|::[\w-]+\([^)]*\)|:[\w-]+/, "").scan(/[a-z][\w-]*/).last || "html"
      [/<#{element}[\s>]|^\s*%?#{element}\b|\btag\.#{element}\b|content_tag\W+#{element}\b/]
    end

    # class="bill total", also over several lines, class: ["bill", "total"], and .bill.total in Haml and Slim.
    def class_name(name)
      /class.*["'\s]#{name}(?=["'\s:])|(?m:class=["'](?:<%.*?%>|[^"'<])*\s#{name}(?=["'\s]))|^\s*[%\w#.-]*\.#{name}(?![\w-])/
    end

    # All rules, as [first line, last line, selectors].
    def rules(css)
      css = css.gsub(%r{/\*.*?\*/}m) { |comment| comment.gsub(/[^\n]/, " ") }
      open = []
      rules = []
      line = 1
      css.scan(/([^{};]*)([{};]|\z)/) do |text, mark|
        first = line + text[/\A\s*/].count("\n")
        line += text.count("\n")
        open.push([first, split(text, open.any? { |_, selectors| selectors.any? })]) if mark == "{"
        next unless mark == "}" && open.any?

        first, selectors = open.pop
        rules << [first, line, selectors] if selectors.any?
      end
      rules
    end

    # Something +nested+ in another rule, like "&:hover" or "td", only counts if it has a name of its own. Else it's a
    # change of the outer rule. "@utility box" and "@theme" are what Tailwind calls ".box" and ":root".
    def split(text, nested)
      text = text.gsub(/\s+/, " ").strip.sub(/\A@utility /, ".").sub(/\A@theme\b.*/, ":root")
      return [] if text.start_with?("@")

      text.split(",").map(&:strip).select { |selector| selector.match?(NAME) || !(nested || selector.match?(/\A(from|to|[\d.]+%)?\z/)) }
    end
  end
end
