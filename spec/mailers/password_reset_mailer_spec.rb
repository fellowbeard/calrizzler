require 'rails_helper'

RSpec.describe PasswordResetMailer, type: :mailer do
  let(:user) { create(:user) }
  let(:token_data) { SecureToken.generate }

  let(:password_reset) do
    create(
      :password_reset,
      user: user,
      token_digest: token_data[:digest]
    )
  end

  let(:mail) do
    described_class.with(
      password_reset: password_reset,
      token: token_data[:token]
    ).reset_password
  end

  let(:reset_url) do
    frontend_url = ENV.fetch('FRONTEND_URL', 'http://localhost:5173')

    "#{frontend_url}/reset-password?token=#{CGI.escape(token_data[:token])}"
  end

  it 'sends the reset instructions to the intended user' do
    expect(mail.to).to eq([user.email])
  end

  it 'uses the expected subject' do
    expect(mail.subject).to eq('Reset your password')
  end

  it 'includes both HTML and plain-text email parts' do
    expect(mail).to be_multipart
    expect(mail.html_part).to be_present
    expect(mail.text_part).to be_present
  end

  it 'includes the reset URL in both email parts' do
    expect(mail.html_part.body.decoded).to include(reset_url)
    expect(mail.text_part.body.decoded).to include(reset_url)
  end

  it 'communicates the expiration period in both email parts' do
    expect(mail.html_part.body.decoded).to include('1 hour')
    expect(mail.text_part.body.decoded).to include('1 hour')
  end

  it 'does not expose the stored token digest' do
    expect(mail.html_part.body.decoded).not_to include(
      password_reset.token_digest
    )

    expect(mail.text_part.body.decoded).not_to include(
      password_reset.token_digest
    )
  end
end
