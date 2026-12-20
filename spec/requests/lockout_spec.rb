require "rails_helper"

RSpec.describe "Locking an account after wrong passwords", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) do
    User.create!(email: "user@example.com", password: "password",
                 password_confirmation: "password", admin: false, hub: "foo")
  end
  let(:locked_message) { I18n.t("devise.failure.locked") }

  def log_in(password)
    post "/users/sign_in", params: { user: { email: user.email, password: password } }
  end

  def lock_out
    10.times { log_in("wrong") }
  end

  it "locks the account after 10 wrong passwords, warning before the last" do
    9.times { log_in("wrong") }
    expect(user.reload).not_to be_access_locked
    expect(response.body).to include(I18n.t("devise.failure.last_attempt"))

    log_in("wrong")
    expect(user.reload).to be_access_locked
    expect(response.body).to include(locked_message)
  end

  it "refuses the right password while the account is locked" do
    user.lock_access!(send_instructions: false)
    log_in("password")
    expect(response.body).to include(locked_message)
    get "/"
    expect(response).to redirect_to(new_user_session_path)
  end

  it "emails a link that unlocks the account" do
    mail = capture_emails { lock_out }.sole
    expect(mail.to).to eq([user.email])
    expect(mail.subject).to eq("Analytics Dashboard unlock instructions")

    link = URI(Nokogiri::HTML(mail.html_part.body.decoded).at_css("a[href*='unlock']")["href"])
    expect(link.path).to eq("/users/unlock")
    expect(mail.text_part.body.decoded).to include(link.to_s)

    get link.request_uri
    expect(response).to redirect_to(new_user_session_path)
    expect(user.reload).not_to be_access_locked

    log_in("password")
    expect(response).to redirect_to(root_path)
  end

  it "lifts the lock by itself an hour after locking" do
    lock_out
    locked_at = user.reload.locked_at

    travel_to(locked_at + 59.minutes) do
      log_in("password")
      expect(response.body).to include(locked_message)
    end

    travel_to(locked_at + 61.minutes) do
      log_in("password")
      expect(response).to redirect_to(root_path)
    end
    expect(user.reload.failed_attempts).to eq(0)
  end

  it "unlocks the account when its password is reset" do
    user.lock_access!(send_instructions: false)
    token = user.send_reset_password_instructions
    put "/users/password", params: { user: { reset_password_token: token,
                                             password: "new-password",
                                             password_confirmation: "new-password" } }
    expect(user.reload).not_to be_access_locked
  end

  describe "the unlock pages" do
    it "asks for an email to send unlock instructions to, in the Dashboard's layout" do
      get "/users/unlock/new"
      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.at_css("header span").text).to eq("Analytics Dashboard")
      expect(page.at_css("main h2").text).to eq("Resend unlock instructions")
    end

    it "sends the unlock email again" do
      user.lock_access!(send_instructions: false)
      mails = capture_emails { post "/users/unlock", params: { user: { email: user.email } } }
      expect(response).to redirect_to(new_user_session_path)
      expect(mails.sole.to).to eq([user.email])
    end

    it "says so when an unlock link is not valid, and offers a new one" do
      get "/users/unlock", params: { unlock_token: "not-a-token" }
      page = response.parsed_body
      expect(page.at_css("main .alert-banner").text).to include("Unlock token is invalid")
      expect(page.at_css("main h2").text).to eq("Resend unlock instructions")
    end
  end
end
