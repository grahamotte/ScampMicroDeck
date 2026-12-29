class AppSchema < GraphQL::Schema
  query Types::QueryType
  mutation Types::MutationType

  use GraphQL::Dataloader
  use GraphQL::Schema::Timeout, max_seconds: 30

  max_depth 15
  max_complexity 500
  complexity_cost_calculation_mode :future

  rescue_from(ActiveRecord::RecordNotFound) do |error|
    raise GraphQL::ExecutionError.new("#{error.model || "record"} not found", extensions: { code: "NOT_FOUND" })
  end

  rescue_from(ActiveRecord::RecordInvalid) do |error|
    raise GraphQL::ExecutionError.new(error.record.errors.full_messages.to_sentence, extensions: { code: "INVALID" })
  end

  def self.unauthorized_field(_error)
    raise GraphQL::ExecutionError.new("unauthorized", extensions: { code: "UNAUTHENTICATED" })
  end
end
