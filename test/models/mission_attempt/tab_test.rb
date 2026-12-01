require "test_helper"

class MissionAttempt::TabTest < ActiveSupport::TestCase
  test "a link tab shows the link's real address and the page its landing names" do
    tab = MissionAttempt::Tab.new(message: messages(:fake_invoice), source: { "link" => "l1" })

    assert_equal "sign_in", tab.landing
    assert_equal "https://larkhill-portal.example.net/login", tab.address
    assert_equal "larkhill-portal.example.net", tab.title
    assert tab.padlock?, "https phishing sites have padlocks too"
    assert_equal "Sign in", tab.button
  end

  test "the outcome makes a page a trap, and decides what its button does, whatever the page looks like" do
    link = links(:fake_invoice_link)
    { %w[ bait_landing sign_in ] => :submit_credentials, %w[ bait_landing portal ] => :submit_credentials,
      %w[ malware download ] => :run_download, %w[ portal sign_in ] => :use_portal,
      %w[ portal download ] => :use_portal, %w[ bait_landing popup ] => :submit_credentials,
      %w[ bait_landing consent ] => :submit_credentials, %w[ malware human_check ] => :run_download,
      %w[ portal human_check ] => :use_portal, %w[ portal payment ] => :use_portal }.each do |(outcome, landing_template), kind|
      link.update!(outcome:, **landing(landing_template))
      tab = MissionAttempt::Tab.new(message: messages(:fake_invoice).reload, source: { "link" => "l1" })

      assert_equal [ outcome != "portal", kind ], [ tab.trap?, tab.press_kind ], "#{outcome} on #{landing_template}"
    end
  end

  test "bait links and disguised programs are traps, and genuine links and documents aren't" do
    assert MissionAttempt::Tab.new(message: messages(:fake_invoice), source: { "link" => "l1" }).trap?
    assert MissionAttempt::Tab.new(message: messages(:fake_invoice), source: { "attachment" => "a1" }).trap?
    assert_not MissionAttempt::Tab.new(message: messages(:real_invoice), source: { "link" => "l1" }).trap?
    assert_not MissionAttempt::Tab.new(message: messages(:real_invoice), source: { "attachment" => "a1" }).trap?
  end

  test "a tab whose link or attachment no longer exists can't be shown" do
    assert_not MissionAttempt::Tab.new(message: messages(:real_invoice), source: { "link" => "l9" }).showable?
    assert_not MissionAttempt::Tab.new(message: messages(:real_invoice), source: { "attachment" => "a9" }).showable?
    assert MissionAttempt::Tab.new(message: messages(:real_invoice), source: { "link" => "l1" }).showable?
  end

  test "a portal tab knows what its button does, and whether it's been pressed" do
    tab = MissionAttempt::Tab.new(message: messages(:real_invoice), source: { "link" => "l1" })

    assert_equal [ "portal", "Approve invoice" ], [ tab.landing, tab.button ]
    assert_not tab.submitted?
    assert MissionAttempt::Tab.new(message: messages(:real_invoice), source: { "link" => "l1" }, submitted: true).submitted?
  end

  test "every attachment prompts before it opens, whether it's a document or a program" do
    document = MissionAttempt::Tab.new(message: messages(:real_invoice), source: { "attachment" => "a1" })
    program = MissionAttempt::Tab.new(message: messages(:fake_invoice), source: { "attachment" => "a1" })

    assert_equal [ "download", "Invoice_4471.pdf", nil ], [ document.landing, document.file_name, document.address ]
    assert_equal [ "download", "Remittance_4471.pdf.exe" ], [ program.landing, program.file_name ]
  end

  test "a download link offers the file named in its URL" do
    links(:fake_invoice_link).update!(actual_url: "https://files.example.net/Invoice_4471.zip", outcome: "malware",
                                      landing_template: "download")
    tab = MissionAttempt::Tab.new(message: messages(:fake_invoice).reload, source: { "link" => "l1" })

    assert_equal "Invoice_4471.zip", tab.file_name
  end

  test "a tab whose link a re-import removed has no address, host or file name" do
    tab = MissionAttempt::Tab.new(message: messages(:fake_invoice), source: { "link" => "l9" })

    assert_not tab.showable?
    assert_nil tab.address
    assert_nil tab.host
    assert_nil tab.file_name
  end
end
