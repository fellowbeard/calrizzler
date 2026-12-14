require 'rails_helper'

RSpec.describe 'Api::V1::Onboarding', type: :request do
  let(:account) { create(:account, onboarding_step: 0) }
  let(:owner) { create(:user, account: account) }
  let(:staff) { create(:user, :staff, account: account) }
  let(:headers) { authorization_headers(owner) }

  def authorization_headers(user)
    token = JwtService.encode(user_id: user.id)

    { 'Authorization' => "Bearer #{token}" }
  end

  def advance_onboarding(step, request_headers: headers)
    patch '/api/v1/account/advance_onboarding',
          params: { current_step: step },
          headers: request_headers,
          as: :json
  end

  describe 'GET /api/v1/account' do
    it 'returns the current onboarding progress' do
      account.update!(onboarding_step: 3)

      get '/api/v1/account', headers: headers

      expect(response).to have_http_status(:ok)
      expect(json).to include(
        'onboarding_step' => 3,
        'onboarding_required' => true
      )
    end

    it 'does not require onboarding for existing accounts' do
      account.update!(onboarding_step: nil)

      get '/api/v1/account', headers: headers

      expect(response).to have_http_status(:ok)
      expect(json).to include(
        'onboarding_step' => nil,
        'onboarding_required' => false
      )
    end
  end

  describe 'PATCH /api/v1/account/advance_onboarding' do
    it 'advances onboarding by one step' do
      advance_onboarding(0)

      expect(response).to have_http_status(:ok)
      expect(account.reload.onboarding_step).to eq(1)
      expect(json).to include(
        'onboarding_step' => 1,
        'onboarding_required' => true
      )
    end

    it 'persists progress across requests' do
      advance_onboarding(0)

      get '/api/v1/account', headers: headers

      expect(response).to have_http_status(:ok)
      expect(json['onboarding_step']).to eq(1)
    end

    it 'advances through every onboarding step' do
      (0..5).each do |step|
        advance_onboarding(step)

        expect(response).to have_http_status(:ok)
        expect(account.reload.onboarding_step).to eq(step + 1)
      end
    end

    it 'completes onboarding from the final step' do
      account.update!(onboarding_step: 6)

      advance_onboarding(6)

      expect(response).to have_http_status(:ok)
      expect(account.reload.onboarding_step).to be_nil
      expect(json).to include(
        'onboarding_step' => nil,
        'onboarding_required' => false
      )
    end

    it 'rejects attempts to skip steps' do
      advance_onboarding(4)

      expect(response).to have_http_status(:conflict)
      expect(json.dig('error', 'code')).to eq('onboarding_step_mismatch')
      expect(account.reload.onboarding_step).to eq(0)
    end

    it 'rejects duplicate advancement requests' do
      advance_onboarding(0)

      expect(response).to have_http_status(:ok)

      advance_onboarding(0)

      expect(response).to have_http_status(:conflict)
      expect(account.reload.onboarding_step).to eq(1)
    end

    it 'rejects attempts to move backward' do
      account.update!(onboarding_step: 3)

      advance_onboarding(1)

      expect(response).to have_http_status(:conflict)
      expect(account.reload.onboarding_step).to eq(3)
    end

    it 'rejects missing current steps' do
      patch '/api/v1/account/advance_onboarding',
            params: {},
            headers: headers,
            as: :json

      expect(response).to have_http_status(:conflict)
      expect(account.reload.onboarding_step).to eq(0)
    end

    it 'rejects invalid current steps' do
      [-1, 7, '0', [], {}].each do |step|
        advance_onboarding(step)

        expect(response).to have_http_status(:conflict)
        expect(account.reload.onboarding_step).to eq(0)
      end
    end

    it 'does not restart completed onboarding' do
      account.update!(onboarding_step: 6)

      advance_onboarding(6)
      advance_onboarding(0)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'code')).to eq('onboarding_already_completed')
      expect(account.reload.onboarding_step).to be_nil
    end

    it 'does not start onboarding for existing accounts' do
      account.update!(onboarding_step: nil)

      advance_onboarding(0)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(account.reload.onboarding_step).to be_nil
    end

    it 'prevents staff from advancing onboarding' do
      advance_onboarding(0, request_headers: authorization_headers(staff))

      expect(response).to have_http_status(:forbidden)
      expect(account.reload.onboarding_step).to eq(0)
    end

    it 'requires authentication' do
      advance_onboarding(0, request_headers: {})

      expect(response).to have_http_status(:unauthorized)
      expect(account.reload.onboarding_step).to eq(0)
    end

    it 'does not modify another account' do
      other_account = create(:account, onboarding_step: 0)

      patch '/api/v1/account/advance_onboarding',
            params: {
              current_step: 0,
              account_id: other_account.id,
            },
            headers: headers,
            as: :json

      expect(response).to have_http_status(:ok)
      expect(account.reload.onboarding_step).to eq(1)
      expect(other_account.reload.onboarding_step).to eq(0)
    end
  end

  describe 'PATCH /api/v1/account' do
    it 'does not allow onboarding progress to be changed through account settings' do
      patch '/api/v1/account',
            params: {
              account: {
                business_name: 'Updated Business',
                onboarding_step: 6,
              },
            },
            headers: headers,
            as: :json

      expect(response).to have_http_status(:ok)
      expect(account.reload.business_name).to eq('Updated Business')
      expect(account.onboarding_step).to eq(0)
    end
  end
end
