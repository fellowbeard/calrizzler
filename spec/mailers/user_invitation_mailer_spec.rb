require 'rails_helper'

RSpec.describe UserInvitationMailer, type: :mailer do
  let(:account) { create(:account) }
  let(:owner) { create(:user, account: account) }
  let(:token_data) { SecureToken.generate }

  let(:invitation) do
    create(
      :user_invitation,
      account: account,
      invited_by: owner,
      token_digest: token_data[:digest]
    )
  end

  let(:mail) do
    described_class.with(
      invitation: invitation,
      token: token_data[:token]
    ).invite
  end

  let(:accept_url) do
    frontend_url = ENV.fetch('FRONTEND_URL', 'http://localhost:5173')

    "#{frontend_url}/accept-invitation?token=#{CGI.escape(token_data[:token])}"
  end

  it 'sends the invitation to the intended recipient' do
    expect(mail.to).to eq([invitation.email])
  end

  it 'includes the business name in the subject' do
    expect(mail.subject).to eq(
      "You're invited to join #{account.business_name}"
    )
  end

  it 'includes both HTML and plain-text email parts' do
    expect(mail).to be_multipart
    expect(mail.html_part).to be_present
    expect(mail.text_part).to be_present
  end

  it 'includes the acceptance URL in both email parts' do
    expect(mail.html_part.body.decoded).to include(accept_url)
    expect(mail.text_part.body.decoded).to include(accept_url)
  end

  it 'does not expose the stored token digest' do
    expect(mail.html_part.body.decoded).not_to include(
      invitation.token_digest
    )

    expect(mail.text_part.body.decoded).not_to include(
      invitation.token_digest
    )
  end
end
