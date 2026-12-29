# Releases (SENTINEL.md, "Releases"): a grant may let its agent put something
# where a lower realm will see it, once what it carries has been read.
#
# sentinel_policies.release    { down_to, default?, effect: review | confirm, guidance? }; {} is none.
#                              Only a person sets it.
# sentinel_requests.release    for a request that went down: { from, to, sink, effect, verdict, rationale,
#                              completion?, model?, recalled_at?, recalled_by? }. The request runs at `to`.
# guidance_changes             a change to a grant's release, before and after
class AddReleasesToTheSentinel < ActiveRecord::Migration[8.1]
  def change
    add_column :sentinel_policies, :release, :jsonb, null: false, default: {}
    add_column :sentinel_requests, :release, :jsonb
    add_column :guidance_changes, :old_release, :jsonb
    add_column :guidance_changes, :new_release, :jsonb
  end
end
