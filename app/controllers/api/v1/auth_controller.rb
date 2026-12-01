class Api::V1::AuthController < Api::V1::BaseController
  skip_before_action :require_current_user, only: [:login, :register]

  def login
    user = find_user

    return render_invalid_credentials unless valid_credentials?(user)
    return render_account_deactivated unless user.active?

    render_authenticated_user(user)
  end

  def register
    user = nil

    Account.transaction do
      account = Account.create!(registration_account_params)

      user = account.users.create!(
        registration_user_params.merge(
          role: 'owner',
          active: true
        )
      )
    end

    render_authenticated_user(user, status: :created)
  rescue ActiveRecord::RecordInvalid => e
    render_validation_errors(e.record)
  rescue ActiveRecord::RecordNotUnique
    render_error(
      code: 'validation_failed',
      message: 'Validation failed.',
      status: :unprocessable_entity,
      details: { email: ['has already been taken'] }
    )
  end

  private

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
