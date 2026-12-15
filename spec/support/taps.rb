# typed: true
# frozen_string_literal: true

require "ask"
require "stringio"
require "tap"
require "trust"
require_relative "casks"

# A tap on disk that isn't trusted, for specs that `include` this.
module TimedTapHelper
  extend T::Helpers

  requires_ancestor { TimedCaskHelper }

  # Writes `tap` as `brew tap` leaves it, with the formula `foo`, which has
  # the options `foo_options`, and the cask `bar`, both at 2.0.
  sig { params(tap: Tap, foo_options: T::Array[String]).void }
  def write_tap(tap, foo_options: [])
    tap.formula_dir.mkpath
    options = foo_options.map { |option| "option #{option.inspect}" }.join("\n")
    (tap.formula_dir/"foo.rb").write <<~RUBY
      class Foo < Formula
        url "https://brew.sh/foo-2.0.tgz"
        #{options}
      end
    RUBY
    tap.cask_dir.mkpath
    (tap.cask_dir/"bar.rb").write(cask_source("bar", "2.0"))
    tap.clear_cache
  end

  # What a run of the block leaves and how it ends: whether `tap` is
  # installed, what brew's trust store lists, and the message of the error
  # brew stops it with for a name it can't load, if any. Removes the tap, the
  # trust store, and the formulae brew has loaded afterwards, for another run.
  sig {
    params(tap: Tap, _block: T.proc.void)
      .returns([T::Boolean, T::Hash[String, T::Array[String]], T.nilable(String)])
  }
  def tap_outcome(tap, &_block)
    # Brew prints what it trusts with `$stderr.ohai`, which `$stderr` loses
    # when brew's spec helper reopens it after a spec.
    $stderr.extend(Utils::Output::Mixin)
    # Brew refuses to write its trust store in a directory the group or
    # others can write, as a spec's `mkpath` makes it under a umask of 002.
    Homebrew::Trust.trust_file.dirname.tap(&:mkpath).chmod(0700)
    error = begin
      yield
      nil
    rescue Homebrew::UntrustedTapError, TapFormulaOrCaskUnavailableError => e
      e.message
    end
    trust = Homebrew::Trust.trust_file
    [tap.installed?, trust.exist? ? JSON.parse(trust.read) : {}, error]
  ensure
    FileUtils.rm_rf [tap.path.parent, Homebrew::Trust.trust_file]
    tap.clear_cache
    Formulary.clear_cache
  end

  # What a run of the block prints and whether it exits, in a terminal that
  # answers `n` to each of brew's questions, on which brew exits.
  sig { params(_block: T.proc.void).returns([String, T::Boolean]) }
  def answering_no(&_block)
    allow(Homebrew::Ask).to receive(:interactive?).and_return(true)
    allow($stdin).to receive(:getch).and_return("n")
    printed = StringIO.new
    stdout = $stdout
    $stdout = printed
    exited = begin
      yield
      false
    rescue SystemExit
      true
    end
    [printed.string, exited]
  ensure
    $stdout = stdout if stdout
  end
end
