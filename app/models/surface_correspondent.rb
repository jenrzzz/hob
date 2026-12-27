# Which surface may put news in which agent's inbox (SENTINEL.md, "News
# from a surface"). A person adds and removes rows (hob:surface:inbox);
# with none, a surface reaches nobody, and nothing a surface or an agent
# does grants it one.
class SurfaceCorrespondent < ApplicationRecord
  belongs_to :plugin
  belongs_to :agent, class_name: "Principal"

  validates :agent_id, uniqueness: { scope: :plugin_id }
  validate :agent_is_an_agent

  private

  def agent_is_an_agent
    errors.add(:agent, "must be an agent") if agent && !agent.agent?
  end
end
