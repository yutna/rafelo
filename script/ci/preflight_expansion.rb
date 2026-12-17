# frozen_string_literal: true

# Shell word normalization for the deploy preflight's RAILS_MASTER_KEY scan:
# brace expansion (unquoted comma lists and sequences, as bash does it),
# followed by ANSI-C `$'…'` decoding. The scan never executes the value.
module PreflightExpansion
  MAX_BRACE_VARIANTS = 1024
  MAX_BRACE_DEPTH = 64

  class InvalidAnsiCError < StandardError; end
  class InvalidBraceExpansionError < StandardError; end

  module_function

  def expand(text)
    brace_variants(text).map { |variant| decode_ansi_c(variant) }
  end

  def brace_variants(text, limit: MAX_BRACE_VARIANTS, depth: 0)
    raise InvalidBraceExpansionError, "a secrets value nests braces too deeply" if depth > MAX_BRACE_DEPTH

    found = expandable_brace(text)
    return [ text ] unless found

    open_index, close_index = found
    alternatives = brace_alternatives(text[(open_index + 1)...close_index], limit: limit)
    return [ text ] unless alternatives
    raise InvalidBraceExpansionError, over_limit_message(limit) if alternatives.length > limit

    out = []
    alternatives.each do |part|
      expanded = brace_variants(text[0...open_index] + part + text[(close_index + 1)..], limit: limit, depth: depth + 1)
      out.concat(expanded)
      raise InvalidBraceExpansionError, over_limit_message(limit) if out.length > limit
    end
    out
  end

  def over_limit_message(limit)
    "a secrets value expands to more than #{limit} brace values"
  end

  def expandable_brace(text)
    state = nil
    index = 0
    while index < text.length
      char = text[index]
      if state == :ansi
        if char == "\\"
          index += 2
          next
        end
        state = nil if char == "'"
        index += 1
        next
      elsif state == :single
        state = nil if char == "'"
        index += 1
        next
      elsif state == :double
        if char == "\\"
          index += 2
          next
        end
        state = nil if char == '"'
        index += 1
        next
      end

      if char == "\\"
        index += 2
        next
      elsif char == "'"
        state = :single
      elsif char == '"'
        state = :double
      elsif char == "$" && text[index + 1] == "'"
        state = :ansi
        index += 2
        next
      elsif char == "$" && text[index + 1] == '"'
        state = :double
        index += 2
        next
      elsif char == "{"
        close = matching_brace(text, index)
        if close
          body = text[(index + 1)...close]
          return [ index, close ] if brace_alternatives(body)
        end
      end
      index += 1
    end
    nil
  end

  def matching_brace(text, open)
    depth = 0
    state = nil
    index = open
    while index < text.length
      char = text[index]
      if state == :ansi
        if char == "\\"
          index += 2
          next
        end
        state = nil if char == "'"
        index += 1
        next
      elsif state == :single
        state = nil if char == "'"
        index += 1
        next
      elsif state == :double
        if char == "\\"
          index += 2
          next
        end
        state = nil if char == '"'
        index += 1
        next
      end

      if char == "\\"
        index += 2
        next
      elsif char == "'"
        state = :single
      elsif char == '"'
        state = :double
      elsif char == "$" && text[index + 1] == "'"
        state = :ansi
        index += 2
        next
      elsif char == "$" && text[index + 1] == '"'
        state = :double
        index += 2
        next
      elsif char == "{"
        depth += 1
      elsif char == "}"
        depth -= 1
        return index if depth.zero?
      end
      index += 1
    end
    nil
  end

  def brace_alternatives(body, limit: MAX_BRACE_VARIANTS)
    sequence = brace_sequence(body, limit: limit)
    return sequence if sequence

    parts = split_brace_parts(body)
    return nil if parts.length < 2

    parts
  end

  def split_brace_parts(body)
    parts = []
    start = 0
    depth = 0
    state = nil
    index = 0
    while index < body.length
      char = body[index]
      if state == :ansi
        if char == "\\"
          index += 2
          next
        end
        state = nil if char == "'"
        index += 1
        next
      elsif state == :single
        state = nil if char == "'"
        index += 1
        next
      elsif state == :double
        if char == "\\"
          index += 2
          next
        end
        state = nil if char == '"'
        index += 1
        next
      end

      if char == "\\"
        index += 2
        next
      elsif char == "'"
        state = :single
      elsif char == '"'
        state = :double
      elsif char == "$" && body[index + 1] == "'"
        state = :ansi
        index += 2
        next
      elsif char == "$" && body[index + 1] == '"'
        state = :double
        index += 2
        next
      elsif char == "{"
        depth += 1
      elsif char == "}"
        depth -= 1 if depth.positive?
      elsif char == "," && depth.zero?
        parts << body[start...index]
        start = index + 1
      end
      index += 1
    end
    parts << body[start..]
    parts
  end

  def brace_sequence(body, limit: MAX_BRACE_VARIANTS)
    numeric = /\A([+-]?\d+)\.\.([+-]?\d+)(?:\.\.([+-]?\d+))?\z/.match(body)
    if numeric
      from_text, to_text, step_text = numeric.captures
      return sequence_values(
        from_text.to_i, to_text.to_i, step_text,
        numeric: true,
        zero_pad: zero_padded?(from_text, to_text),
        width: [ from_text.length, to_text.length ].max,
        limit: limit
      )
    end

    alpha = /\A([A-Za-z])\.\.([A-Za-z])(?:\.\.([+-]?\d+))?\z/.match(body)
    return nil unless alpha

    from_text, to_text, step_text = alpha.captures
    sequence_values(
      from_text.ord, to_text.ord, step_text,
      numeric: false,
      zero_pad: false,
      width: 0,
      limit: limit
    )
  end

  def zero_padded?(*bounds)
    bounds.any? { |bound| bound.sub(/\A-/, "").match?(/\A0\d/) }
  end

  def sequence_values(from, to, step_text, numeric:, zero_pad:, width:, limit:)
    increment = step_text.to_s.empty? ? 1 : step_text.to_i.abs
    increment = 1 if increment.zero?
    direction = from <= to ? 1 : -1
    count = ((to - from).abs / increment) + 1
    raise InvalidBraceExpansionError, over_limit_message(limit) if count > limit

    delta = increment * direction
    values = []
    current = from
    while direction.positive? ? current <= to : current >= to
      values << if numeric
        zero_pad ? format("%0#{width}d", current) : current.to_s
      else
        current.chr
      end
      current += delta
    end
    values
  end

  def decode_ansi_c(text)
    out = +""
    state = nil
    index = 0
    while index < text.length
      char = text[index]
      if state == :single
        state = nil if char == "'"
        out << char
        index += 1
        next
      elsif state == :double
        if char == "\\"
          out << char << text[index + 1].to_s
          index += 2
          next
        end
        state = nil if char == '"'
        out << char
        index += 1
        next
      end

      if char == "\\"
        out << char << text[index + 1].to_s
        index += 2
      elsif char == "'"
        state = :single
        out << char
        index += 1
      elsif char == '"'
        state = :double
        out << char
        index += 1
      elsif char == "$" && text[index + 1] == "'"
        close = ansi_c_close(text, index)
        return out << text[index..] unless close

        out << decode_ansi_c_body(text[(index + 2)...close])
        index = close + 1
      else
        out << char
        index += 1
      end
    end
    out
  end

  def ansi_c_close(text, start)
    index = start + 2
    while index < text.length
      if text[index] == "\\"
        index += 2
      elsif text[index] == "'"
        return index
      else
        index += 1
      end
    end
    nil
  end

  def ansi_c_character(codepoint)
    codepoint.chr(Encoding::UTF_8)
  rescue RangeError
    raise InvalidAnsiCError, "a secret value has an invalid ANSI-C escape"
  end

  def decode_ansi_c_body(body)
    body.gsub(/\\(x[0-9A-Fa-f]{1,2}|u[0-9A-Fa-f]{1,4}|U[0-9A-Fa-f]{1,8}|[0-7]{1,3}|c.|.)/) do
      escape = Regexp.last_match(1)
      case escape
      when /\Ax(.+)\z/ then ansi_c_character(Regexp.last_match(1).hex)
      when /\Au(.+)\z/ then ansi_c_character(Regexp.last_match(1).hex)
      when /\AU(.+)\z/ then ansi_c_character(Regexp.last_match(1).hex)
      when /\A[0-7]+\z/ then ansi_c_character(escape.to_i(8))
      when /\Ac(.)\z/ then (Regexp.last_match(1).ord & 0x1f).chr
      when "n" then "\n"
      when "t" then "\t"
      when "r" then "\r"
      when "a" then "\a"
      when "b" then "\b"
      when "e", "E" then "\e"
      when "f" then "\f"
      when "v" then "\v"
      else escape
      end
    end
  end
end
