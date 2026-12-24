# A slip a persona is under (MEMORY.md, "A slip"): the one a person gave her
# (`current`) and the ones that have ended (`past`). Not her memory, and not
# hers to read: state, like a dose, kept where she has no tool that looks.
class AddSlipToPersonas < ActiveRecord::Migration[8.1]
  def change
    add_column :personas, :slip, :jsonb, null: false, default: {}
  end
end
