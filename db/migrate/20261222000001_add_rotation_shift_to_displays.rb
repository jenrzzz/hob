# Next board by hand (DISPLAY.md, "Boards and rotations"): how many seconds
# a screen's rotation runs ahead of the clock, moved on by a double-click.
class AddRotationShiftToDisplays < ActiveRecord::Migration[8.1]
  def change
    add_column :displays, :rotation_shift, :bigint, null: false, default: 0
  end
end
