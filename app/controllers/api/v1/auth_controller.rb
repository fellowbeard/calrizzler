class Api::V1::AuthController < Api::V1::BaseController
  skip_before_action :require_current_user, only: [:identify, :login, :register]

  def identify
    email = normalized_identification_email

    return render_invalid_email unless email

    response.headers['Cache-Control'] = 'no-store'

    render json: {
      next_step: identification_next_step(email),
    }, status: :ok
  end

  def login
    user = find_user

    return render_invalid_credentials unless valid_credentials?(user)
    return render_account_deactivated unless user.active?

    render_authenticated_user(user)
  end

  def register
    user = Account.transaction do
      account = Account.create!(
        registration_account_params.merge(
          onboarding_step: Account::ONBOARDING_STEPS[:welcome]
        )
      )

      owner = account.users.build(
        registration_user_params.merge(
          role: 'owner',
          active: true
        )
      )

      owner.save!(context: :registration)
      owner
    end

    render_authenticated_user(user, status: :created)
  rescue ActiveRecord::RecordInvalid => e
    render_validation_errors(e.record)
  rescue ActiveRecord::RecordNotUnique
    render_duplicate_email
  end

  private

  def normalized_identification_email
    return unless params[:email].is_a?(String)

    email = TextFormatter.email(params[:email])

    return if email.blank?
    return if email.bytesize > 254
    return unless URI::MailTo::EMAIL_REGEXP.match?(email)

    email
  end

  def identification_next_step(email)
    return 'login' if User.exists?(email: email)
    return 'invitation' if pending_invitation?(email)

    'register'
  end

  def pending_invitation?(email)
    UserInvitation
      .where(email: email, accepted_at: nil)
      .where('expires_at > ?', Time.current)
      .exists?
  end

  def render_invalid_email
    render_error(
      code: 'validation_failed',
      message: 'Please enter a valid email address.',
      status: :unprocessable_entity,
      details: { email: ['is invalid'] }
    )
  end

  def registration_account_params
    params.require(:account).permit(
      :business_name,
      :timezone
    )
  end

  def registration_user_params
    params.require(:user).permit(
      :first_name,
      :last_name,
      :email,
      :password,
      :password_confirmation
    )
  end

  def render_authenticated_user(user, status: :ok)
    token = JwtService.encode(user_id: user.id)

    render json: {
      token: token,
      user: UserSerializer.new(user).as_json,
    }, status: status
  end

  def find_user
    email = TextFormatter.email(params[:email])
    return if email.blank?

    User.find_by(email: email)
  end

  def valid_credentials?(user)
    user&.authenticate(params[:password])
  end

  def render_invalid_credentials
    render_error(
      code: 'invalid_credentials',
      message: 'Invalid email or password.',
      status: :unauthorized
    )
  end

  def render_account_deactivated
    render_error(
      code: 'account_deactivated',
      message: 'Your account has been deactivated. Contact your account owner for access.',
      status: :forbidden
    )
  end
end
