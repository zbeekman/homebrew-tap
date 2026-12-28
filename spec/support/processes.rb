# typed: true
# frozen_string_literal: true

require "open3"

# A command in a process of its own, as other specs load parts of brew the
# command may not, for specs that `include` this.
module TimedProcessHelper
  # What `command`, one of this tap's, prints to stdout and to stderr when run
  # with `argv`, with only what brew's boot and the command itself load. It has
  # the test prefix, no API, and `true` for its calls to brew; the mocks of the
  # calling spec don't reach it.
  sig { params(command: String, argv: String).returns([String, String]) }
  def run_alone(command, *argv)
    env = { "HOMEBREW_BREW_FILE" => "/usr/bin/true", "HOMEBREW_NO_INSTALL_FROM_API" => "1",
            "HOMEBREW_TEST_TMPDIR" => TEST_TMPDIR }
    script = "require ARGV.shift; Homebrew::AbstractCommand.command(ARGV.shift).new(ARGV).run"
    file = (Pathname.new(__FILE__).dirname.parent.parent/"cmd/#{command}.rb").to_s
    stdout, stderr = Bundler.with_unbundled_env do
      Open3.capture3(env, *HOMEBREW_RUBY_EXEC_ARGS.map(&:to_s), "-r#{HOMEBREW_LIBRARY_PATH}/global",
                     "-e", script, file, command, *argv)
    end
    [stdout, stderr]
  end
end
