# Base for every MCP tool (conventions shared with Keventer and Fugazzeta, see
# docs/mcp.md). Resolves the user behind the OAuth token in the Authorization
# header, answers in JSON text, and never lets a Ruby backtrace reach the
# client.
class ApplicationTool < ActionTool::Base
  DEFAULT_LIMIT = 25
  MAX_LIMIT = 100

  # A domain refusal raised anywhere inside an operation: answered as
  # {status: "error"} with its message.
  class Refusal < StandardError; end

  # MCP annotations: clients approve reads without asking and warn before
  # writes. fast-mcp keeps annotations per class without inheriting them, so
  # the base gives the default (read-only) and each tool declares what differs.
  def self.annotations(annotations_hash = nil)
    return super if annotations_hash

    default_annotations.merge(super)
  end

  def self.default_annotations = { read_only_hint: true, open_world_hint: false }

  # tools/list is loaded whole into every chat: drop the "not null" and
  # minLength 1 that fast-mcp adds to every `filled` argument. dry-schema still
  # enforces them server-side (Fugazzeta #122).
  def self.input_schema_to_json
    compact_schema(super)
  end

  def self.compact_schema(node)
    case node
    when Hash
      node.each_with_object({}) do |(key, value), compacted|
        next if key.to_s == "not" && value.is_a?(Hash) && value.transform_keys(&:to_s) == { "type" => "null" }
        next if key.to_s == "minLength" && value == 1

        compacted[key] = compact_schema(value)
      end
    when Array then node.map { |value| compact_schema(value) }
    else node
    end
  end
  private_class_method :compact_schema

  # Tools with several operations declare them; `call` dispatches to the
  # private method of the same name. The first one is the default.
  def self.operations(*names)
    const_set(:OPERATIONS, names.map(&:to_s).freeze)
  end

  def call(operation: nil, **args)
    operation ||= self.class::OPERATIONS.first
    unless self.class::OPERATIONS.include?(operation)
      return error("Unknown operation #{operation.inspect}. Valid ones: #{self.class::OPERATIONS.join(', ')}")
    end

    send(operation, **args)
  end

  # fast-mcp hands the tool whatever the caller sent, and dry-schema quietly
  # ignores undeclared keys: answer with the tool's real arguments instead of
  # an ArgumentError. Any other exception is logged and answered with its
  # message only — fast-mcp would send the whole backtrace.
  def call_with_schema_validation!(**args)
    unknown = args.keys.map(&:to_s) - known_arguments
    return [ unknown_arguments(unknown), _meta ] if unknown.any?

    super
  rescue Refusal => e
    [ error(e.message), _meta ]
  rescue ActiveRecord::RecordInvalid => e
    [ error(e.record.errors.full_messages), _meta ]
  rescue FastMcp::Tool::InvalidArgumentsError
    raise
  rescue StandardError => e
    Rails.logger.error("MCP tool #{self.class.tool_name}: #{e.class}: #{e.message}")
    Rails.error.report(e, handled: true, source: "mcp")
    [ error("Internal error (#{e.class.name}). It was logged; try again or report it with suggest_mcp_improvement."), _meta ]
  end

  def current_user
    return @current_user if defined?(@current_user)

    @current_user = OauthAccess.authenticate(headers["authorization"].to_s.delete_prefix("Bearer "))
  end

  private

  # The envelope every list answers with. `total` is the whole point: a caller
  # that sees 25 of 137 can narrow the search, while a bare list of 25 reads as
  # the whole world (Keventer).
  def listing(key, scope, limit:, narrow:)
    total = scope.count
    items = scope.limit(clamp_limit(limit)).map { |record| yield record }
    envelope = { returned: items.size, total: total, truncated: total > items.size }
    if envelope[:truncated]
      envelope[:note] = "#{total} matched; these are the first #{items.size}. Narrow with #{narrow}, " \
                        "or raise limit (max #{MAX_LIMIT})."
    end
    envelope.merge(key => items).to_json
  end

  def clamp_limit(limit) = (limit || DEFAULT_LIMIT).to_i.clamp(1, MAX_LIMIT)

  def error(messages) = { status: "error", errors: Array(messages) }.to_json

  def refuse!(message) = raise(Refusal, message)

  def find!(model, id, noun: model.model_name.human.downcase)
    refuse!("#{noun}: id is required") if id.blank?
    model.find_by(id: id) || refuse!("No #{noun} with id #{id}")
  end

  def parse_date(value, field)
    return if value.blank?

    Date.iso8601(value.to_s)
  rescue Date::Error
    refuse!("#{field}: #{value.inspect} is not a date; use YYYY-MM-DD")
  end

  def check_enum!(model, attribute, value)
    return if value.blank?

    valid = model.public_send(attribute.to_s.pluralize).keys
    refuse!("#{attribute}: unknown value #{value.inspect}. Valid ones: #{valid.join(', ')}") unless valid.include?(value)
  end

  def consultant!(id, field)
    return if id.blank?

    user = User.assignable.find_by(id: id)
    user || refuse!("#{field}: no active consultant with id #{id}. List them with the users tool.")
  end

  def known_arguments = self.class.input_schema.key_map.map(&:name)

  def unknown_arguments(unknown)
    error("Unknown argument#{'s' if unknown.size > 1} #{unknown.map(&:inspect).join(', ')}. " \
          "#{self.class.tool_name} takes: #{known_arguments.join(', ')}")
  end
end
