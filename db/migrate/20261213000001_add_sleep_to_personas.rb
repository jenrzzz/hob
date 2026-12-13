# A persona's sleep (MELUZINA.md, "The night"): while she is asleep, when
# it began, when it ends and the dreams it holds; after, how the last one
# went. Not her memory: the state she is in, like a dose or a wake.
class AddSleepToPersonas < ActiveRecord::Migration[8.1]
  def change
    add_column :personas, :sleep, :jsonb, null: false, default: {}
  end
end
