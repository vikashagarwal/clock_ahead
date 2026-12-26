# frozen_string_literal: true

module ClockAhead
  # The report for a CI summary page or a GitHub issue. Everything that comes from the tests stands in code marks, so
  # that an @name or #123 in it does not call anyone or link to anything.
  class Markdown < Report
    TITLE = "## clock_ahead"

    def text
      "#{TITLE}\n\n#{super}\n#{checked}\n"
    end

    private

    def checked
      "<sub>#{@result.total} tests checked on #{@result.today} in #{@result.runs} runs with clock_ahead #{VERSION}.</sub>"
    end

    def heading(text)
      "### #{text.tr("\n", " ").delete_suffix(":")}"
    end

    def item(finding, *details)
      lines = ["- **#{inline(finding.name)}**"]
      lines << inline(location(finding)) if finding.location
      lines.concat(details.compact)
      lines << inline(finding.error) if finding.error
      lines.join("  \n  ")
    end

    def list(names)
      "\n#{names.map { |name| "- #{inline(name)}" }.join("\n")}"
    end

    def code(text)
      "\n#{output(text)}"
    end

    def output(text)
      fence = "`" * [3, longest_run(text) + 1].max
      "#{fence}\n#{text}\n#{fence}"
    end

    def inline(text)
      text = text.tr("\n", " ")
      marks = "`" * (longest_run(text) + 1)
      space = " " if text.start_with?("`") || text.end_with?("`")
      "#{marks}#{space}#{text}#{space}#{marks}"
    end

    def longest_run(text)
      text.scan(/`+/).map(&:size).max || 0
    end
  end
end
