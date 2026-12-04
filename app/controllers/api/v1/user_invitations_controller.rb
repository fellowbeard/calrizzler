class Api::V1::UserInvitationsController < Api::V1::BaseController
  skip_before_action :require_current_user, only: :accept
  before_action :require_owner, only: [:index, :create]

  def index
    invitations = current_account.user_invitations.order(created_at: :desc)

    render json: invitations.map { |invitation| UserInvitationSerializer.new(invitation).as_json }
  end

  def create
    token_data = SecureToken.generate

    invitation = UserInvitation.new(
      account: current_account,
      invited_by: current_user,
      email: invitation_params[:email],
      role: invitation_role,
      token_digest: token_data[:digest],
      expires_at: 2.days.from_now
    )

    if invitation.save
      UserInvitationMailer
        .with(invitation: invitation, token: token_data[:token])
        .invite
        .deliver_now

      render json: UserInvitationSerializer.new(invitation).as_json, status: :created
    else
      render_validation_errors(invitation)
    end
  end

  def accept
    invitation = find_invitation

    return render_invalid_invitation unless invitation

    user = invitation.with_lock do
      next unless invitation.usable?

      accept_invitation(invitation)
    end

    return render_unusable_invitation unless user

    render json: UserSerializer.new(user).as_json, status: :created
  rescue ActiveRecord::RecordInvalid => e
    render_validation_errors(e.record)
  rescue ActiveRecord::RecordNotUnique
    render_duplicate_email
  end

  private

  def find_invitation
    token = params.require(:token)

    UserInvitation.find_by(
      token_digest: SecureToken.digest(token)
    )
  end

  def accept_invitation(invitation)
    user = User.create!(
      account: invitation.account,
      first_name: accept_params[:first_name],
      last_name: accept_params[:last_name],
      email: invitation.email,
      role: invitation.role,
      password: accept_params[:password],
      password_confirmation: accept_params[:password_confirmation]
    )

    invitation.update!(accepted_at: Time.current)

    user
  end

  def render_invalid_invitation
    render_error(
      code: 'invalid_invitation',
      message: 'Invitation is invalid.',
      status: :unprocessable_entity
    )
  end

  def render_unusable_invitation
    render_error(
      code: 'invalid_invitation',
      message: 'Invitation has expired or has already been accepted.',
      status: :unprocessable_entity
    )
  end

  def invitation_params
    params.expect(invitation: [:email])
  end

  def invitation_role
    role = params.dig(:invitation, :role)

    role if role.is_a?(String)
  end

  def accept_params
    params.require(:user).permit(
      :first_name,
      :last_name,
      :password,
      :password_confirmation
    )
  end
end
