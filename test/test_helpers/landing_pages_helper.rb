# Text for each landing template that needs some, so any link can be given any look:
#
#   links(:real_invoice_link).update!(**landing("consent"))
module LandingPagesHelper
  LANDING_PAGES = {
    "viewer" => { "document" => "Budget.xlsx", "shared_by" => "Priya Nair" },
    "popup" => { "address" => "https://login.larkhill.example/" },
    "payment" => { "payee" => "Tidemark Supply", "amount" => "£1,240.00" },
    "consent" => { "app" => "Larkhill Calendar", "permissions" => [ "See your calendar" ] },
    "human_check" => { "steps" => [ "Tick the box above.", "Press Enter, then press Continue." ] }
  }.freeze

  def landing(template)
    { landing_template: template, page: LANDING_PAGES.fetch(template, {}), portal_action: ("Approve invoice" if template == "portal") }
  end
end
