# The desk helper (clients/desk), for a computer to install from. Nothing
# secret: a computer needs a code from the Hob app to report anything.
#
# GET /desk/install.sh, /desk/install.ps1, /desk/desk.js, /desk/browsing.js, /desk/desk.ps1, /desk/Desk.cs, /desk/Firefox.cs
class DeskController < ActionController::API
  FILES = %w[install.sh install.ps1 desk.js browsing.js desk.ps1 Desk.cs Firefox.cs].index_with { |name| Rails.root.join("clients/desk", name) }.freeze

  def show
    path = FILES[params[:file]] or return head(:not_found)
    base = ENV["HOB_CLIENT_URL"].presence&.chomp("/") || request.base_url
    render plain: path.read.gsub("__HOB_URL__", base)
  end
end
