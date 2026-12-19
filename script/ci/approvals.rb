# frozen_string_literal: true

require "json"
require "net/http"
require "open3"
require "uri"

# Shared CODEOWNERS and review readers for the pull request checks (WF-03).
module Approvals
  RATCHET_FILES = [ "config/ratchets.yml", "engines/*/config/ratchets.yml" ].freeze

  module_function

  # CODEOWNERS is read from the merge base when one is given, so a pull
  # request cannot remove its own guard path or add an owner to approve
  # itself (WF-03). The value loads the file once for a whole diff.
  class Codeowners
    # GitHub's search order: .github/, the root, then docs/.
    LOCATIONS = %w[.github/CODEOWNERS CODEOWNERS docs/CODEOWNERS].freeze

    # One parsed CODEOWNERS line: a gitignore-style pattern and its owners.
    # GitHub's documented differences from gitignore are that `!` and `[ ]`
    # do not work, and that a whitespace-preceded `#` starts an inline
    # comment after the owners.
    class Entry
      FLAGS = File::FNM_PATHNAME | File::FNM_EXTGLOB | File::FNM_DOTMATCH

      attr_reader :pattern, :owners

      def initialize(pattern, owners)
        @pattern = pattern.b.freeze
        @owners = owners.map { |owner| owner.b.freeze }.freeze
        @globs = compile(@pattern).freeze
      end

      def match?(path)
        @globs.any? { |glob| File.fnmatch?(glob, path.b, FLAGS) }
      end

      private

      # A leading slash anchors the pattern; a pattern without a slash matches
      # at any depth. A trailing slash or `/**` marks a directory: it owns the
      # directory's contents, not a sibling file beside it. A last segment
      # without a wildcard also names a directory, so it owns what is below it.
      def compile(pattern)
        directory = pattern.end_with?("/".b) || pattern.end_with?("/**".b)
        body = pattern.delete_prefix("/".b)
        body = body.delete_suffix("/**".b) if body.end_with?("/**".b)
        body = body.delete_suffix("/".b) if body.end_with?("/".b)
        return [] if body.empty?

        anchored = pattern.start_with?("/".b) || body.include?("/".b)
        base = anchored ? body : "**/".b + body
        contents = base + "/**/*".b
        last = body.split("/".b).last.to_s

        if directory
          [ contents ]
        elsif last.match?(/[*?\[\]{}]/n)
          [ base ]
        else
          [ base, contents ]
        end
      end
    end

    def self.load(root, base: nil)
      if base && !base.to_s.empty?
        validate_base!(root, base)
        LOCATIONS.each do |candidate|
          listing, status = Open3.capture2(
            "git", "-C", root, "ls-tree", "--name-only", base, "--", candidate, err: File::NULL
          )
          abort "approvals: cannot list #{candidate} at #{base}" unless status.success?
          next if listing.strip.empty?

          output, show_status = Open3.capture2(
            "git", "-C", root, "show", "#{base}:#{candidate}", err: File::NULL
          )
          abort "approvals: cannot read #{candidate} at #{base}" unless show_status.success?

          return new(parse(output))
        end
        return new([])
      end

      LOCATIONS.each do |candidate|
        path = File.join(root, candidate)
        return new(parse(File.binread(path))) if File.file?(path)
      end
      new([])
    end

    def self.validate_base!(root, base)
      _output, status = Open3.capture2(
        "git", "-C", root, "rev-parse", "--verify", "#{base}^{commit}", err: File::NULL
      )
      abort "approvals: invalid base #{base}" unless status.success?
    end

    def self.parse(text)
      text.to_s.b.each_line(chomp: true).filter_map { |line| parse_line(line) }
    end

    def self.parse_line(line)
      stripped = line.strip
      return if stripped.empty? || stripped.start_with?("#".b)

      stripped = stripped.sub(/\s+#.*\z/n, "".b)
      pattern, *tokens = stripped.split
      return if pattern.nil?

      owners = tokens.map { |token| owner_login(token) }
      return if owners.any?(&:nil?)

      Entry.new(pattern, owners).freeze
    end

    # GitHub accepts @username, @org/team-name, or an account email. Any other
    # token makes the line invalid, as GitHub skips invalid lines.
    def self.owner_login(token)
      return token.delete_prefix("@".b) if token.start_with?("@".b)
      return token if token.match?(/\A[^@\s]+@[^@\s]+\z/n)

      nil
    end
    private_class_method :parse_line, :owner_login

    def initialize(entries)
      @entries = entries.freeze
    end

    # GitHub gives the last matching pattern precedence. An entry with no
    # owners clears ownership for that path; it is not a guard.
    def owners_for(path)
      return [] if Approvals.ratchet_file?(path)

      entry = entries.reverse_each.find { |candidate| candidate.match?(path) }
      entry ? entry.owners : []
    end

    def guard_entry?(path)
      owners_for(path).any?
    end

    # The ratchet rule is "any listed owner", not a per-path owner. Teams and
    # emails cannot be matched to a review login, so callers must decide what
    # to do when they are the only owners.
    def user_owner_logins
      entries.flat_map(&:owners).select { |owner| Approvals.approvable_owner?(owner) }.uniq.freeze
    end

    def unsupported_owners
      entries.flat_map(&:owners).reject { |owner| Approvals.user_owner?(owner) }.uniq.freeze
    end

    private

    attr_reader :entries
  end

  def codeowners(root, base: nil)
    Codeowners.load(root, base: base)
  end

  def parse_codeowners(text)
    Codeowners.parse(text)
  end

  # The template ships @OWNER as a placeholder. It parses as a user login, but
  # it cannot approve a guard change; the bootstrap replaces it on the base
  # branch (WF-03, #1994).
  PLACEHOLDER_OWNERS = %w[OWNER].freeze

  def placeholder_owner?(owner)
    PLACEHOLDER_OWNERS.include?(owner.to_s)
  end

  # @usernames are stripped to logins; a team keeps `org/team`, and an email
  # keeps its `@`. Only a bare login can match a review's user.login.
  def user_owner?(owner)
    !owner.include?("/") && !owner.include?("@")
  end

  # One owner check shared by guard_approval and ratchet: a bare user login
  # that is not the template placeholder can approve (WF-03, #1994, #2008).
  def approvable_owner?(owner)
    user_owner?(owner) && !placeholder_owner?(owner)
  end

  def guard_entry?(codeowners, path)
    codeowners.guard_entry?(path)
  end

  def ratchet_file?(path)
    pattern = path.b
    File.fnmatch?("config/ratchets.yml".b, pattern) ||
      File.fnmatch?("engines/*/config/ratchets.yml".b, pattern, File::FNM_PATHNAME)
  end

  def changed_files(root, base)
    # Rename detection would hide a guard file moved to an unguarded path.
    # NUL separation keeps git from quoting a non-ASCII, spaced, or quoted
    # path, which would otherwise hide a guard file from the matcher (WF-03).
    # Read the output as bytes so a path with invalid UTF-8 does not raise.
    output, status = Open3.capture2(
      "git", "-C", root, "diff", "--name-only", "-z", "--no-renames", "#{base}...HEAD"
    )
    abort "approvals: git diff failed for base #{base}" unless status.success?

    output.b.split("\0".b).reject(&:empty?)
  end

  def reviews(file: nil, pr: nil, repository: nil)
    return JSON.parse(File.read(file)) if file

    abort "approvals: PR_NUMBER or HEAD_REF is required to read reviews" if pr.nil? || pr.to_s.empty?
    abort "approvals: GITHUB_REPOSITORY is required to read reviews" if repository.to_s.empty?

    api_get("/repos/#{repository}/pulls/#{pr}/reviews?per_page=100") do |path|
      output, status = Open3.capture2("gh", "api", "--paginate", "--slurp", path, err: File::NULL)
      JSON.parse(output).flatten(1) if status.success?
    end
  end

  # The latest review state per login over every review, with the commit it
  # reviewed: a later review replaces the same login's earlier state, while a
  # change request from any login keeps blocking every approval (WF-03).
  def latest_states(reviews)
    reviews.each_with_object({}) do |review, states|
      login = review.dig("user", "login")
      next if login.nil?

      state = review["state"].to_s.upcase
      next unless %w[APPROVED CHANGES_REQUESTED DISMISSED].include?(state)

      states[login] = { state: state, commit: review["commit_id"].to_s }
    end
  end

  # An approval counts only when its author is not the pull request author
  # (WF-03): an agent or owner cannot approve its own change. The merge_group
  # payload has no pull request user, so the author is resolved from the PR
  # number; a missing gh fails closed with nil instead of reaching the network.
  def pull_request_author(repository:, number:)
    return if repository.to_s.empty? || number.to_s.empty?

    output, status = Open3.capture2(
      "gh", "api", "repos/#{repository}/pulls/#{number}", "--jq", ".user.login", err: File::NULL
    )
    login = output.strip
    status.success? && !login.empty? ? login : nil
  rescue Errno::ENOENT
    nil
  end

  # CI has no pull-request permission by default. Use the authenticated gh
  # client when it works, then the public API (the check fails closed if the
  # repository is private and no token is available).
  def api_get(path)
    value = begin
      yield(path)
    rescue Errno::ENOENT
      nil
    end
    return value unless value.nil?

    public_api_get(path)
  rescue JSON::ParserError
    abort "approvals: GitHub API returned invalid JSON for #{path}"
  end

  def public_api_get(path)
    results = []
    page = 1
    loop do
      separator = path.include?("?") ? "&" : "?"
      uri = URI("https://api.github.com#{path}#{separator}per_page=100&page=#{page}")
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 10) do |http|
        request = Net::HTTP::Get.new(uri)
        request["Accept"] = "application/vnd.github+json"
        request["User-Agent"] = "rafelo-ci"
        http.request(request)
      end
      abort "approvals: GitHub API failed for #{path}" unless response.is_a?(Net::HTTPSuccess)

      body = JSON.parse(response.body)
      return body unless body.is_a?(Array)

      results.concat(body)
      break unless response["link"].to_s.include?('rel="next"')

      page += 1
    end
    results
  end

  # Logins with a live approval. A change request anywhere blocks every
  # approval, and the author of the pull request never counts (WF-03). An
  # approval counts only when it was submitted against the current head; a
  # review without a commit_id fails closed when a head is known. Without a
  # head SHA (merge_group/canary fixtures), keep the recorded order.
  def approved_logins(reviews, author: nil, head_sha: nil)
    head = head_sha.to_s
    states = latest_states(reviews)
    return [] if states.values.any? { |entry| entry[:state] == "CHANGES_REQUESTED" }

    author = author.to_s.strip.downcase
    return [] if author.empty?

    states.filter_map do |login, entry|
      next unless entry[:state] == "APPROVED"
      next unless head.empty? || entry[:commit] == head
      next if login.casecmp?(author)

      login.downcase
    end
  end

  def approved_by_owner?(owners, reviews, author: nil, head_sha: nil)
    approvals = approved_logins(reviews, author: author, head_sha: head_sha)
    owners.any? { |owner| approvable_owner?(owner) && approvals.include?(owner.downcase) }
  end

  def pull_request_number(pr, head_ref)
    return pr if pr && !pr.to_s.empty?

    match = head_ref.to_s.match(%r{/pr-(\d+)(?:-|$)})
    match && match[1]
  end
end
