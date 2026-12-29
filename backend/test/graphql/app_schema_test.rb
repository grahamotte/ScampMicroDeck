require "test_helper"

class AppSchemaTest < ActiveSupport::TestCase
  class Probe < Types::BaseObject
    graphql_name "AppSchemaTestProbe"
    field_class Types::RootField

    field :missing, String, access: :public
    field :invalid, String, access: :public

    def missing = User.find(SecureRandom.uuid)
    def invalid = User.create!(email: "", password: "password123")
  end

  class ProbeSchema < AppSchema
    query Probe
  end

  def test_unauthorized_root_field_returns_unauthenticated_error
    error = graphql_error("{ viewer { id } }", scopes: [])

    assert_equal "unauthorized", error["message"]
    assert_equal "UNAUTHENTICATED", error.dig("extensions", "code")
  end

  def test_missing_record_returns_not_found
    error = ProbeSchema.execute("{ missing }", context: { scopes: [] }).to_h["errors"].first

    assert_equal "User not found", error["message"]
    assert_equal "NOT_FOUND", error.dig("extensions", "code")
  end

  def test_invalid_record_returns_invalid
    error = ProbeSchema.execute("{ invalid }", context: { scopes: [] }).to_h["errors"].first

    assert_equal "Email can't be blank", error["message"]
    assert_equal "INVALID", error.dig("extensions", "code")
  end

  def test_unhandled_errors_raise
    error = assert_raises(RuntimeError) { execute_graphql("mutation { triggerError }", scopes: []) }

    assert_equal "Test backend error", error.message
  end

  def test_rejects_deep_queries
    query = "{ __schema { types { fields { type { #{"ofType { " * 12}name#{" }" * 12} } } } } }"

    assert_match "exceeds max depth", graphql_error(query)["message"]
  end

  def test_rejects_complex_queries
    fragments = 8.times.map { |i| "fragment F#{i} on __Type { a: ofType { ...F#{i + 1} } b: ofType { ...F#{i + 1} } }" }
    query = "{ __schema { types { ...F0 } } } #{fragments.join(" ")} fragment F8 on __Type { name }"

    assert_match "exceeds max complexity of 500", graphql_error(query, scopes: [])["message"]
  end

  def test_allows_full_introspection
    options = %i[include_deprecated_args include_schema_description include_is_repeatable include_specified_by_url include_is_one_of]

    assert_equal "Query", graphql_data(GraphQL::Introspection.query(**options.index_with(true)), scopes: []).dig("__schema", "queryType", "name")
  end

  class ClockProbe < Types::BaseObject
    graphql_name "AppSchemaTestClockProbe"
    field_class Types::RootField

    field :advance, String, access: :public do
      argument :seconds, Integer
    end

    def advance(seconds:)
      timeout = context.schema.trace_options_for(:default).fetch(:timeout)
      context.namespace(timeout)[:state][:timeout_at] -= seconds * 1000
      "advanced"
    end
  end

  class ClockSchema < AppSchema
    query ClockProbe
  end

  def test_stops_resolving_fields_after_thirty_seconds
    result = ClockSchema.execute("{ advance(seconds: 31) late: advance(seconds: 0) }", context: { scopes: [] }).to_h

    assert_equal({ "advance" => "advanced", "late" => nil }, result["data"])
    assert_equal [ "Timeout on AppSchemaTestClockProbe.advance" ], result["errors"].pluck("message")
  end

  def test_keeps_resolving_fields_before_thirty_seconds
    result = ClockSchema.execute("{ advance(seconds: 25) late: advance(seconds: 0) }", context: { scopes: [] }).to_h

    assert_equal({ "data" => { "advance" => "advanced", "late" => "advanced" } }, result)
  end

  def test_every_root_field_declares_access
    [ AppSchema.query, AppSchema.mutation ].each do |type|
      type.fields.each_value do |field|
        assert_kind_of Types::RootField, field
        assert_predicate field.access, :present?, "#{type.graphql_name}.#{field.name} has no access"
      end
    end
  end

  def test_public_root_fields
    public_fields = [ AppSchema.query, AppSchema.mutation ].flat_map do |type|
      type.fields.values.select { |field| field.access.include?(:public) }.map { |field| "#{type.graphql_name}.#{field.name}" }
    end

    assert_equal [ "Query.healthCheck", "Mutation.createToken", "Mutation.triggerError" ].sort, public_fields.sort
  end
end
