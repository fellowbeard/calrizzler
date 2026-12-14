class Api::V1::AccountsController < Api::V1::BaseController
  before_action :require_owner, only: [:update, :advance_onboarding]

  def show
    render json: AccountSerializer.new(current_account).as_json
  end

  def update
    if current_account.update(account_params)
      render json: AccountSerializer.new(current_account).as_json
    else
      render_validation_errors(current_account)
    end
  end

  def advance_onboarding
    account = current_account

    account.with_lock do
      return render_onboarding_completed unless account.onboarding_required?
      return render_onboarding_step_mismatch unless params[:current_step] == account.onboarding_step

      account.update!(onboarding_step: account.next_onboarding_step)
    end

    render json: AccountSerializer.new(account).as_json
  rescue ActiveRecord::RecordInvalid => e
    render_validation_errors(e.record)
  end

  private

  def render_onboarding_completed
    render_error(
      code: 'onboarding_already_completed',
      message: 'Onboarding is not required for this account.',
      status: :unprocessable_entity
    )
  end

  def render_onboarding_step_mismatch
    render_error(
      code: 'onboarding_step_mismatch',
      message: 'Your onboarding progress has changed. Please refresh and try again.',
      status: :conflict
    )
  end

  def account_params
    params.require(:account).permit(
      :business_name,
      :timezone,
      :phone,
      :address_line1,
      :address_line2,
      :city,
      :state,
      :postal_code
    )
  end
end
