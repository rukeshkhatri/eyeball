# frozen_string_literal: true

require "yaml"

module Eyeball
  # The texts that changed in a locale file, and the code that shows them.
  class Texts
    PLURALS = %w[zero one two few many other].freeze

    # Where Rails looks for the label of a field.
    LABELS = %w[activerecord.attributes helpers.label simple_form.labels].freeze

    # The keys that changed, without the language: "bills.show.title".
    attr_reader :keys

    def initialize(sources, before, now)
      before, now = [before, now].map { |yaml| read(yaml) }
      @sources = sources
      @keys = (before.keys | now.keys).reject { |key| before[key] == now[key] }
      @shown = {}
      @below = {}
      @keys.each { |key| above(key).each { |name| (@below[name] ||= []) << key } }
    end

    # The conditions under which a piece of code (see Page) shows a text, or nil if it doesn't.
    def conditions(key, piece, scope)
      (@shown[[piece, scope]] ||= shown(piece, scope))[key]
    end

    private

    def shown(piece, scope)
      return {} unless @sources.code?(piece)

      texts = @sources.code(*piece).references(:text).map { |text| [text.name.start_with?(".") ? "#{scope}#{text.name}" : text.name, text.conditions] }
      (texts + labels(piece, scope)).each_with_object({}) do |(name, conditions), found|
        matching(name).each { |key| found[key] ||= conditions }
      end
    end

    # "bills.show.title" is found by "bills", "bills.show" and its full name.
    def above(key)
      key.split(".").reduce([]) { |names, part| [*names, [names.last, part].compact.join(".")] }
    end

    # The label of a field in bills/_form is most likely activerecord.attributes.bill.amount.
    def labels(piece, scope)
      model = scope.to_s.split(".")[-2]&.singularize
      @sources.code(*piece).references(:field).flat_map do |field|
        LABELS.map { |place| ["#{place}.#{model}.#{field.name}", field.conditions] }
      end
    end

    # t("bills.show") can return all texts below it, and "bills.*" stands for any of them.
    def matching(name)
      name.include?("*") ? keys.select { |key| File.fnmatch(name, key) } : @below.fetch(name, [])
    end

    # { "bills.show.title" => ["Bill"] }, with a text for each language in the file, and without "one" and "other".
    def read(yaml)
      languages = YAML.safe_load(yaml.to_s, permitted_classes: [Symbol, Date, Time], aliases: true)
      return {} unless languages.is_a?(Hash)

      languages.values.grep(Hash).each_with_object({}) { |texts, found| collect(texts, [], found) }
    rescue Psych::Exception
      {}
    end

    def collect(texts, path, found)
      texts.each do |key, value|
        if value.is_a?(Hash) && (value.keys.map(&:to_s) - PLURALS).any?
          collect(value, [*path, key], found)
        else
          (found[[*path, key].join(".")] ||= []) << value
        end
      end
    end
  end
end
