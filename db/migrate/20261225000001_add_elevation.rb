# A fresh passkey for the companion app's sensitive actions (Elevation): the
# one-time code says what it is for, and the key says until when it is raised.
class AddElevation < ActiveRecord::Migration[8.1]
  def change
    add_column :sign_in_grants, :purpose, :string, null: false, default: "sign_in"
    add_column :api_keys, :elevated_until, :datetime
  end
end
