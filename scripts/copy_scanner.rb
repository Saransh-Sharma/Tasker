# frozen_string_literal: true

require 'pathname'
require 'strscan'
require_relative 'copy_voice_rules'

# Finds the text a person reads in Swift source and works out what each string
# is for (DESIGN.md "Voice and copy"). Shared by copy_inventory.rb, which
# measures the copy, and check_copy_voice.rb, which ratchets it.
#
# A small lexer walks the whole file, so strings on their own line, inside a
# ternary, a `switch` arm, a `message:` closure or an interpolation are all
# seen. For each literal it keeps the open brackets around it and reads
# outward: the argument label, the call, the assignment, then the property or
# function and its type. The first of these that says what the string is for
# decides its role. It is a heuristic; it does not compile anything.
#
# Exempting one string from a length budget: consent, privacy and data-loss
# text may run long. Put the marker on the string's line or on the line above.
# The reason is required; a marker without one is ignored.
#
#   // copy:allow(length) consent: names everything that leaves the phone
#   Text("…")
#
# Only `length` can be allowed inline. Exceptions to the word lists belong in
# `CopyVoiceRules::ALLOWED`, with a reason, where they are reviewed together.
module CopyScanner
  ROOT = Pathname.new(__dir__).parent
  SOURCE_GLOBS = %w[
    LifeBoard/**/*.swift
    LifeBoardWidgets/**/*.swift
    LifeBoardWatch/**/*.swift
    LifeBoardWatchWidgets/**/*.swift
    LifeBoardShareExtension/**/*.swift
    Packages/*/Sources/**/*.swift
  ].freeze

  ROLES = %w[
    button title section receipt notification-title notification-body
    empty-title empty-body error alert support field label
    a11y-label a11y-hint body
  ].freeze

  # Words. `title` and `section` share the lint's budget of 5; DESIGN.md asks
  # for 3 on screen titles and section headers, which source cannot tell apart
  # from card titles.
  BUDGET = {
    'button' => 3, 'title' => 5, 'section' => 5, 'receipt' => 6,
    'notification-title' => 5, 'notification-body' => 12,
    'empty-title' => 5, 'empty-body' => 10, 'error' => 12, 'alert' => 15,
    'support' => 10, 'field' => 3, 'label' => 4,
    'a11y-label' => 6, 'a11y-hint' => 6, 'body' => 12
  }.freeze

  Literal = Struct.new(:line, :text, :role, :shape, :allow_length)
  Frame = Struct.new(:open, :callee, :stmt, :index)

  ALLOW_LENGTH = %r{//\s*copy:allow\(length\)\s+\S}.freeze

  # Calls whose arguments never reach a person.
  SKIP_CALLEE = /\A(?:
      print|debugPrint|fatalError|assert\w*|precondition\w*|os_log|NSLog|log|log[A-Z]\w*|Logger|OSLog
    | NS(?:Predicate|SortDescriptor|FetchRequest|Error|RegularExpression|Expression|UserActivity|Attribute\w*|Number|Color|Image)
    | UserDefaults|Notification|Name|URL|URLQueryItem|URLComponents|UUID|DateFormatter|Locale|TimeZone|Selector|Regex
    | Image|UIImage|Color|UIColor|Font|Animation|DispatchQueue|Task|Bundle|Set|Date|Decimal|Data|CodingKeys
    | UN\w*Identifier|UIApplicationShortcutIcon
    | has[A-Z]\w*|contains\w*|containsWord|starts|firstIndex|lastIndex|range|matches|replacing\w*|trimming\w*
    | components|split|joined|removing\w*|caseInsensitive\w*|localizedCaseInsensitive\w*|compare
    | accessibilityIdentifier|homeCardEvidence|id|tag|matchedGeometryEffect|coordinateSpace|named|focused
    | forKey|string|bool|integer|object|value|set|setValue|setAttributes|removeObject|array|dictionary|data
    | event|begin|end|interval|signpost\w*|trace|track|capture\w*Telemetry|emit\w*|breadcrumb
    | appendingPath\w*|url|path|execute|query|prepare|addAttribute|setLocalizedDateFormatFromTemplate|dateFormat
    | AppStorage|SceneStorage|UserInfoKey|localRequest|upsert|fetchRequest|entity|appendInterpolation
  )\z/x.freeze
  LOG_RECEIVER = /(?:\A|\.)(?:\w*[Ll]ogger|\w*[Tt]elemetry|\w*[Aa]nalytics|LoggingService|PerformanceTrace|TaskerPerformanceTrace|UserDefaults|defaults|\w*FeatureFlags)(?:\(\))?(?:\.shared)?\./.freeze

  # Argument labels, properties and variables that hold keys, not copy.
  SKIP_NAME = /(?:
      identifier|(?<![a-z])id|I[Dd]s?|[Kk]eys?|[Ss]ymbols?|[Ss]ymbolName|systemImage|systemName|[Ii]con(?:Name)?|[Ii]mage(?:Name)?
    | [Aa]sset(?:Name)?|[Uu][Rr][Ll]|[Dd]omain|[Cc]ode|[Pp]ath|[Ff]ormat|[Ff]ormatter|[Tt]emplate|[Cc]omment|bundle|table|[Ee]vent(?:Name)?
    | [Qq]uery|[Kk]eywords?|[Aa]liases|[Pp]hrases|[Ss]ynonyms|[Ss][Qq][Ll]|[Pp]refix|suffix|[Pp]redicate|[Ss]eparator|[Ee]ntity(?:Name)?
    | withExtension|forResource|ofType|subdirectory|encoding|hex|[Tt]oken|[Ss]lug|[Ss]chema|[Rr]oute|[Ss]cheme|[Hh]ost
    | process|category|subsystem|[Pp]attern|options|metadata|userInfo|fields|payload|arguments|role|with|of|by|tag
    | [Ss]ystemPrompt\w*|[Pp]romptTemplate|[Pp]romptText|[Pp]romptBlock|[Ii]nstructions(?:Text)?|rawValue|debugDescription|diagnostic\w*|[Ff]ileName|[Ff]ilename
  )\z/x.freeze

  # Name of a label, variable, property or function => role. First match wins.
  NAME_ROLES = [
    ['a11y-hint', /accessibilityHint|[Vv]oiceOverHint/],
    ['a11y-label', /accessibility|[Vv]oiceOver|\Aspoken|Spoken/],
    ['error', /[Ee]rror|[Ff]ailure|\A\w*[Ii]ssue\z|LocalizedDescriptionKey/],
    ['alert', /\w(?:Confirm|Confirmation)(?:Title|Message)\z/],
    ['receipt', /[Rr]eceipt|[Tt]oast|[Ss]nackbar|\Aundo\w*(?:Message|Title|Text|Label)\z/],
    ['empty-title', /\Aempty\w*(?:Title|Headline)|Empty\w*Title/],
    ['empty-body', /\Aempty|Empty(?:Message|State|Body|Text|Copy|Detail)/],
    ['field', /[Pp]laceholder/],
    ['support', /[Ss]ubtitle|[Ss]ubhead|[Dd]etail|[Ff]ooter|[Ff]ootnote|[Cc]aption|[Ss]ummary|[Ee]xplanation|[Ss]upport|[Dd]escription|[Hh]int\z|[Rr]eason|[Bb]lurb|[Rr]ationale|\A[Nn]ote\z|limitations|consequence/],
    ['support', /(?:[Rr]ecommended|[Nn]ext|[Ss]uggested)Action\z/],
    ['button', /(?:[Bb]utton|[Aa]ction|[Cc]onfirm|[Cc]ancel|[Cc]ta|CTA|[Pp]rimary|[Ss]econdary|[Dd]ismiss|[Rr]etry|[Ss]ubmit|[Ss]ave)(?:Title|Label|Text|Name|Copy)?\z|\Averb\z/],
    ['section', /[Ss]ection(?:Title|Header|Name)?\z|[Ee]yebrow|[Hh]eader(?:Title)?\z|[Kk]icker/],
    ['title', /[Tt]itle|[Hh]eadline|[Hh]eading|\Aquestion\z/],
    ['body', /[Mm]essage|[Pp]rompt\z|[Bb]ody|[Tt]ext\z|[Cc]opy\z|[Ll]ine\z|[Cc]ontent\z/],
    ['label', /[Ll]abel|[Nn]ame\z|[Ss]tatus|[Vv]alue\z|[Oo]ption|[Cc]hip|[Bb]adge|[Uu]nit\z/]
  ].freeze

  # Type or component name => the role its own `title`/`label`/`text` plays.
  ACTION_TYPE = /(?:Button|Action|Command|CTA|MenuItem|Verb)s?\z/.freeze
  EMPTY_TYPE = /Empty|ContentUnavailable/.freeze
  RECEIPT_TYPE = /Receipt|Snackbar|Toast|Notice\z/.freeze
  NOTIFICATION_TYPE = /Notification|Reminder(?:Policy|Copy|Content|Request|Text)/.freeze
  ERROR_TYPE = /Error\z|Failure\z/.freeze
  ROW_TYPE = /(?:Row|Option|Pill|Chip|Tile|Tag|Badge|Metric|Stat|Fact|Preset|Toggle|Picker)s?\z/.freeze
  ALERT_CALL = /\A(?:alert|confirmationDialog|Alert|UIAlertController)\z/.freeze

  LOCALIZED_CALL = /\A(?:LocalizedStringResource|LocalizedStringKey|NSLocalizedString|AttributedString|IntentDialog)\z/.freeze
  ERROR_TEXT = /\A(?:Couldn['’]t|Can['’]t|Unable to|Could not)\b/.freeze

  # Seed data for UI tests and store screenshots, and a developer smoke run.
  SEED_FILES = /UITest|MarketingScreenshot|DebugSmoke/.freeze
  # Colour values, type names and wire-format keys rather than words.
  MACHINE_TEXT = /\A#\h{3,8}\z|\A(?:[A-Z][a-z]+){3,}\z|\b[a-z]+_[a-z_]+\b/.freeze

  # Text a model or a database reads, wherever it is written.
  PROMPT_TEXT = /\AYou are (?:EVA|Eva|an?|the)\b|\bReturn (?:one|only)\b.*\bJSON\b|\bCite its\b|\A(?:SELECT|INSERT|UPDATE|DELETE|CREATE|ALTER|DROP|PRAGMA)\b.*\b(?:FROM|INTO|SET|TABLE|INDEX|ON)\b/.freeze

  module_function

  def files(scopes = [])
    found = SOURCE_GLOBS.flat_map { |glob| Dir.glob(ROOT.join(glob).to_s) }.uniq.sort
    found.select! { |path| scopes.any? { |scope| path.start_with?(scope) } } unless scopes.empty?
    found.reject { |path| excluded?(path) }
  end

  def excluded?(path)
    path =~ CopyVoiceRules::PROMPT_FILES || path =~ CopyVoiceRules::NON_UI_FILES || path =~ SEED_FILES ||
      path =~ /Tests?\.swift\z|Preview/
  end

  # What the text says, for counting and matching: escapes decoded and each
  # interpolation reduced to a space (or `fill`).
  def plain(text, fill = ' ')
    CopyVoiceRules.without_interpolations(text, fill).gsub(/\\[nrt]/, ' ').gsub(/\\(["'\\])/, '\1')
  end

  # An interpolation counts as one word; a lone "·" or "→" as none.
  def word_count(text)
    plain(text, 'X').split(/\s+/).count { |word| word =~ /[\p{L}\p{N}]/ }
  end

  def scan(source)
    Lexer.new(source).literals
  end

  # One pass over a file. `frames` holds the brackets open at this point; each
  # frame's `stmt` is the code of the current statement or argument with
  # strings and closed brackets blanked.
  class Lexer
    PLAIN = %r{[^"#/(){}\[\],;\n]+}.freeze

    def initialize(source)
      @source = source
      @allowed_lines = source.each_line.with_index(1).select { |line, _| line =~ ALLOW_LENGTH }.map(&:last)
    end

    def literals
      @found = []
      @scanner = StringScanner.new(@source)
      @line = 1
      @frames = [Frame.new('top', nil, +'', 0)]
      code(nil)
      @found
    end

    private

    # Reads code until the end, or until the `)` that closes an interpolation.
    def code(floor)
      until @scanner.eos?
        if (text = @scanner.scan(PLAIN))
          stmt << text
        elsif @scanner.scan(/\n/)
          @line += 1
          newline
        elsif @scanner.scan(%r{//[^\n]*})
          next
        elsif @scanner.scan(%r{/\*})
          body = @scanner.scan_until(%r{\*/}) || @scanner.scan(/.*/m)
          @line += body.count("\n")
        elsif (hashes = @scanner.scan(/#+(?=")/))
          body = @scanner.scan_until(/"#{hashes}/) || ''
          body += @scanner.scan_until(/"""#{hashes}/) || '' if body == "\"\"\"#{hashes}"
          @line += body.count("\n")
          stmt << '""'
        elsif @scanner.scan(/"""/)
          string(true)
        elsif @scanner.scan(/"/)
          string(false)
        elsif (open = @scanner.scan(/[(\[{]/))
          @frames << Frame.new(open, open == '(' ? tail(stmt)[/([\w.]+(?:\(\)\.\w+)*)[?!]?\s*(?:<[^<>]*>)?\z/, 1] : nil, +'', 0)
        elsif (close = @scanner.scan(/[)\]}]/))
          return if floor && @frames.size == floor

          @frames.pop if @frames.size > 1
          stmt << { ')' => '()', ']' => '[]', '}' => '{}' }[close]
        elsif @scanner.scan(/,/)
          if @frames.last.open == '{' || @frames.last.open == 'top'
            stmt << ','
          else
            @frames.last.index += 1
            stmt.clear
          end
        elsif @scanner.scan(/;/)
          stmt.clear
        else
          stmt << @scanner.getch
        end
      end
    end

    def stmt
      @frames.last.stmt
    end

    # Patterns anchored at the end only need the end; long statements are slow.
    def tail(text)
      text.length > 160 ? text[-160..-1] : text
    end

    # A line break ends a statement unless the code plainly continues.
    def newline
      frame = @frames.last
      return frame.stmt << ' ' unless frame.open == '{' || frame.open == 'top'

      ending = tail(frame.stmt)
      return frame.stmt << ' ' if ending =~ /(?:[=?,+&|<>]|(?<!\bcase)[^:\w\s"\])}]:|\blet|\bvar|->|\breturn|\bin)\s*\z/ && ending !~ /\bin\s*\z/
      return frame.stmt << ' ' if @scanner.check(/\s*(?:[.?+]|:|&&|\|\||==|=[^=]|\{|->|header:|footer:|label:|message:|actions:|where\b|else\b)/) && frame.stmt =~ /\S/

      frame.stmt.clear
    end

    def string(multiline)
      start = @line
      text = +''
      before = @found.size
      floor_frames = @frames.dup
      loop do
        break if @scanner.eos?

        if (piece = @scanner.scan(/[^"\\\n]+/))
          text << piece
        elsif @scanner.scan(/\\\(/)
          from = @scanner.pos
          @frames << Frame.new('interp', nil, +'', 0)
          code(@frames.size)
          @frames = floor_frames.dup
          text << '\\(' << @source.byteslice(from, @scanner.pos - from)
        elsif (hex = @scanner.scan(/\\u\{\h+\}/))
          text << [hex[/\h+(?=\})/].hex].pack('U')
        elsif @scanner.scan(/\\\n\s*/)
          @line += 1
        elsif (escape = @scanner.scan(/\\./))
          text << escape
        elsif @scanner.scan(/\n/)
          @line += 1
          break unless multiline

          text << ' '
        elsif multiline ? @scanner.scan(/"""/) : @scanner.scan(/"/)
          break
        else
          text << @scanner.getch
        end
      end
      add(start, multiline ? text.gsub(/\s+/, ' ').strip : text, before)
      stmt << '""'
    end

    def add(line, text, before)
      return if CopyVoiceRules.machine_string?(text.sub(/(?<=\w)[.…!?:]+\z/, '')) || CopyScanner.plain(text) !~ /\p{L}/
      return if CopyScanner.plain(text) =~ MACHINE_TEXT || text =~ PROMPT_TEXT
      return if @scanner.check(/\s*(?:==|!=|~=)/)
      return if @frames.last.open == '[' && @scanner.check(/\s*:/) && stmt !~ /\?/
      return if stmt =~ /(?:==|!=|~=)\s*\z/

      role, shape = Context.new(@frames, text).role
      return unless role

      allow = @allowed_lines.include?(line) || @allowed_lines.include?(line - 1)
      @found.insert(before, Literal.new(line, text, role, shape, allow))
    end
  end

  # Reads outward from one literal to decide its role.
  class Context
    def initialize(frames, text)
      @frames = frames
      @text = text
      @localized = false # wrapped in String(localized:) or the like
      @shown = false     # handed straight to something that draws it
      @shape = nil
    end

    def role
      found = walk
      return nil if found.nil? || found == :skip
      return nil unless readable?(found)

      found = 'support' if found == 'button' && !@shown && @text =~ /\.\z/
      found = 'error' if @text =~ ERROR_TEXT && !%w[a11y-label a11y-hint notification-title notification-body].include?(found)
      [found, @shape || (@localized ? 'localized' : nil)]
    end

    private

    # Unwrapped strings in a loosely named place count only when they read as
    # words for a person: a capital first letter, or more than one word.
    def readable?(role)
      return true if @shown || @localized

      plain = CopyScanner.plain(@text).strip
      return false if @text =~ /\A[a-z]+[:=|]/ || plain =~ /\w=(?:\s|\z)|::/
      # A bare list of lowercase phrases is something to match against.
      return false if @frames.last.open == '[' && @text =~ /\A\p{Ll}/
      return plain =~ /\s/ && @text =~ /\A[\p{Lu}‘“"\\]/ if @weak

      plain =~ /\A\P{Ll}*\p{Lu}/ || (plain =~ /\p{L}{2}/ && @text =~ /\S\s/) || role.start_with?('a11y')
    end

    def walk
      position = @frames.size - 1
      while position >= 0
        frame = @frames[position]
        found = case frame.open
                when '(' then from_call(frame, position)
                when '[' then from_list(frame)
                when 'interp' then nil
                else from_statement(frame, position)
                end
        return found if found

        position -= 1
      end
      @localized || @shown ? 'body' : :skip
    end

    def from_list(frame)
      key = frame.stmt[/\A\s*([\w.]+)\s*:/, 1]
      return nil unless key

      @localized || key =~ /LocalizedDescription/ ? by_name(key) : nil
    end

    def from_call(frame, position)
      stmt = frame.stmt
      return :skip if stmt =~ /(?:==|!=|~=)\s*(?:\w+\()?\z/

      label = stmt[/\A\s*(\w+)\s*:/, 1]
      path = frame.callee.to_s
      callee = path.split('.').last.to_s
      owner = position.positive? ? @frames[position - 1].stmt : ''
      return tuple_role(label) if callee.empty? || %w[return in if else].include?(callee)
      return :skip if "#{path}." =~ LOG_RECEIVER || (callee =~ SKIP_CALLEE && !@localized)
      return :skip if owner =~ /@(?:AppStorage|SceneStorage|Environment|available|objc)\z/

      if callee == 'String'
        return :skip if label && !%w[localized defaultValue format].include?(label)

        @localized = true if %w[localized defaultValue].include?(label)
        return nil
      end
      if callee =~ LOCALIZED_CALL
        return :skip if label =~ /\A(?:comment|table|bundle|tableName|locale)\z/

        @localized = true
        return nil
      end
      return shown('support', 'support') if callee == 'IntentDescription'

      called(callee, label, frame)
    end

    def tuple_role(label)
      return nil unless label
      return :skip if label =~ SKIP_NAME && !@localized

      by_name(label)
    end

    def called(callee, label, frame)
      if label.nil? && frame.index.zero?
        case callee
        when 'Text'
          @shown = true
          @shape ||= 'text'
          return nil
        when 'Label'
          @shown = true
          @shape ||= 'text'
          return button_label? ? 'button' : 'label'
        when 'Button', 'Menu', 'Link', 'ShareLink' then return shown('button', 'button')
        when 'Toggle' then return shown('label', 'button')
        when 'Picker', 'Stepper', 'LabeledContent', 'DatePicker', 'Gauge', 'ProgressView', 'DisclosureGroup', 'ColorPicker', 'Tab', 'ControlGroup'
          return shown('label', 'text')
        when 'TextField', 'SecureField', 'TextEditor' then return shown('field', 'field')
        when 'navigationTitle', 'configurationDisplayName' then return shown('title', 'title')
        when 'navigationSubtitle' then return shown('support', 'support')
        when 'description' then return shown('support', 'support')
        when 'Section', /Section(?:Header|Title|Label)\z/, /\A(?:Section)?Header\z/, /Eyebrow/ then return shown('section', 'title')
        when 'accessibilityLabel', 'accessibilityValue' then return shown('a11y-label', 'a11y-label')
        when 'accessibilityHint', 'help' then return shown('a11y-hint', 'a11y-hint')
        when ALERT_CALL then return shown('alert', 'alert')
        when 'ContentUnavailableView' then return shown('empty-title', 'title')
        when 'badge' then return shown('label', 'text')
        end
      end
      return shown('button', 'button') if callee == 'accessibilityAction' && label == 'named'
      return shown('field', 'field') if label == 'prompt' && callee =~ /Field|Editor|searchable/

      if label.nil?
        # An argument with no label: the call's own name is all there is.
        return shown('title', 'title') if callee =~ /Title\z/ && callee =~ /\A\p{Lu}/
        return shown('button', 'button') if callee =~ /Button(?:Label)?\z/
        return shown('receipt', 'body') if callee =~ /Receipt|Snackbar|Toast|Notice\z|\Areceipt/ && (@localized || prose?)
        return shown('label', 'text') if callee =~ /\A\p{Lu}/ && callee =~ ROW_TYPE && @text =~ /\A[\p{Lu}\\]/
        return 'error' if callee =~ /\A(?:failed|fail|error|show\w*Error|unavailable)\z/ && (@localized || prose?)

        @weak = true
        return nil if @shown || callee =~ /\A(?:append|insert)\z/
        return 'body' if @localized || (prose? && callee =~ /\A\p{Lu}/)

        return :skip
      end

      return :skip if label =~ SKIP_NAME && !@localized && !@shown

      weak_name(label)
      found = by_name(label)
      return found if found.nil?

      in_type(found, callee, label)
    end

    # What a `title:` or `message:` is depends on whose it is.
    def in_type(role, owner, name)
      return role if owner.nil? || owner.empty?

      if owner =~ ALERT_CALL
        return %w[title body].include?(role) ? 'alert' : role
      end
      generic = %w[title label body support].include?(role)
      return role unless generic

      return 'button' if owner =~ ACTION_TYPE && %w[title label].include?(role) && name !~ /[Ss]tatus|[Vv]alue/

      if owner =~ NOTIFICATION_TYPE && owner !~ /Settings|Permission|View\z|Row\z|Section\z/
        return 'notification-title' if role == 'title'
        return 'notification-body' if %w[body support].include?(role)
      end
      return role == 'title' ? 'empty-title' : 'empty-body' if owner =~ EMPTY_TYPE && role != 'label'
      return 'receipt' if owner =~ RECEIPT_TYPE && (role == 'body' || role == 'title')
      return 'error' if owner =~ ERROR_TYPE && role != 'label'
      return 'label' if owner =~ ROW_TYPE && role == 'title'

      role
    end

    def by_name(name)
      hit = NAME_ROLES.find { |_, pattern| name =~ pattern }
      hit && hit.first
    end

    def weak_name(name)
      @weak = true if name =~ /\A(?:reason|name|status|value|text|label|note|content|description|summary|body|kind)\z/ && !@shown && @text !~ /\A\p{Lu}/
    end

    def shown(role, shape)
      @shown = true
      @shape = shape if @shape.nil? || @shape == 'text'
      role
    end

    def prose?
      @text =~ /\A[\p{Lu}‘“"\\]/ && @text =~ /\s/
    end

    # Text or Label inside `Button { … } label: { … }`. A stack of several lines
    # is a tappable row, not a button title.
    def button_label?
      between = headers.take_while { |header| header !~ /label:\s*\z/ }
      return false if between.any? { |header| header =~ /\b(?:VStack|ZStack|ForEach|Grid|Lazy\w+)\s*(?:\(\))?\s*\z/ }

      headers.any? { |header| header =~ /\b(?:Button|Menu|ShareLink|Link|NavigationLink)\s*(?:\(\)|\{\}|\s)*label:\s*\z|\b(?:ShareLink|Link|NavigationLink)\s*(?:\(\))?\s*\z/ }
    end

    # The code just before each `{` around the literal, innermost first, up to
    # the nearest declaration.
    def headers
      list = []
      (@frames.size - 1).downto(1) do |position|
        next unless @frames[position].open == '{'

        header = @frames[position - 1].stmt
        break if header =~ /\b(?:var|func|struct|class|enum|extension)\s+\w+/

        list << header
      end
      list
    end

    def from_statement(frame, position)
      stmt = frame.stmt
      return :skip if stmt =~ /\bcase\b[^:]*\z/ && stmt !~ /\bcase\s+\w+\s*=\s*\z/

      # `let title = …`, `errorMessage = …`, `static let foo: String = …`
      if stmt !~ /\A\s*(?:if|guard|while|switch|return)\b/ &&
         (target = assigned(stmt))
        lhs = target.gsub(/[?!\[\]()]/, '')
        name = lhs.split('.').last.to_s
        return raw_value if stmt =~ /\A\s*(?:indirect\s+)?case\s/
        return :skip if name =~ SKIP_NAME && !@localized
        return "notification-#{name == 'title' ? 'title' : 'body'}" if lhs =~ /\A(?:\w*[cC]ontent)\.(?:title|subtitle|body)\z/

        @shape ||= 'constant' if stmt =~ /\bstatic\b/
        weak_name(name)
        return settle(by_name(name), name, position)
      end
      return nil if frame.open == 'top'

      header = @frames[position - 1].stmt
      return :skip if header =~ /#Preview|\b(?:struct|enum)\s+\w*Previews?\b|PreviewProvider/

      if header =~ /(?:\A|\s|\)|\})message:\s*\z/ then return 'alert'
      elsif header =~ /header:\s*\z/ then return 'section'
      elsif header =~ /footer:\s*\z/ then return 'support'
      elsif @shown && button_label? then return 'button'
      elsif header =~ /description:\s*\z/ then return 'empty-body'
      end

      declared = header[/\b(?:var|func)\s+`?(\w+)/, 1]
      return nil unless declared
      # Drawn by the view body it sits in, which says nothing about its role.
      return 'body' if @shown && @shape == 'text'
      return :skip if declared =~ SKIP_NAME && !@localized
      return :skip unless @localized || stmt =~ /\A\s*(?:return\b|case\b.*:|default\s*:|)[^=]*\z/

      @shape ||= 'returned'
      weak_name(declared)
      settle(by_name(declared), declared, position)
    end

    # The left side of the statement's last plain `=`, without its type.
    def assigned(stmt)
      at = stmt.rindex(/(?<![=!<>~])=(?!=)/)
      return nil unless at

      stmt[0...at].sub(/\+\z/, '').strip.sub(/(?<=\w):\s[^()]*\z/, '')[/\S+\z/]
    end

    # `case show = "Show"`: shown only when it reads as words.
    def raw_value
      @text =~ /\A\p{Lu}/ && @text =~ /\s/ ? 'label' : :skip
    end

    # A named role, corrected by the type the declaration belongs to.
    def settle(role, name, position)
      type = nil
      position.downto(1) do |outer|
        next unless @frames[outer].open == '{'

        type = @frames[outer - 1].stmt[/\b(?:struct|class|enum|actor|extension)\s+([\w.]+)/, 1]
        break if type
      end
      type = type.to_s.split('.').last
      if role.nil?
        @weak = true
        role = if type =~ RECEIPT_TYPE then 'receipt'
               elsif type =~ ERROR_TYPE then 'error'
               else 'body'
               end
      end
      in_type(role, type, name)
    end
  end
end
