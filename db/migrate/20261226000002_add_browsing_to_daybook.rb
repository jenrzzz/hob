# The sites a person visits, from the browsers on their own computers
# (DAYBOOK.md, "Browsing"). The visits are activity_spans.
class AddBrowsingToDaybook < ActiveRecord::Migration[8.1]
  def change
    add_column :daybook_settings, :browsing, :boolean, null: false, default: false                 # keep the sites they visit
    add_column :daybook_settings, :browsing_from, :datetime                                        # nothing visited before this is kept
    add_column :daybook_settings, :hidden_sites, :string, array: true, null: false, default: []    # never kept
    add_column :computers, :browsed_at, :datetime                                                  # when it last told of a browser
  end
end
