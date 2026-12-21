# The weather board (DISPLAY.md, "The weather board"): one call per NWS
# forecast discussion, a few a day, to rewrite it for a desk screen.
class AddWeatherWriterRole < ActiveRecord::Migration[8.1]
  CHAIN = [
    { "provider" => "anthropic", "model" => "claude-sonnet-5-5", "params" => { "max_tokens" => 2048 } },
    { "provider" => "anthropic", "model" => "claude-haiku-4-5-20251001", "params" => { "max_tokens" => 2048 } }
  ].freeze

  def up
    now = connection.quote(Time.current)
    execute <<~SQL
      INSERT INTO model_roles (role, chain, created_at, updated_at)
      VALUES ('weather-writer', #{connection.quote(CHAIN.to_json)}, #{now}, #{now})
      ON CONFLICT (role) DO NOTHING
    SQL
  end

  def down
    execute "DELETE FROM model_roles WHERE role = 'weather-writer'"
  end
end
