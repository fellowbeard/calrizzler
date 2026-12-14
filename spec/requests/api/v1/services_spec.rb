require 'rails_helper'

RSpec.describe 'Api::V1::Services', type: :request do
  let(:account) { create(:account) }
  let(:owner) { create(:user, account: account, role: 'owner') }
  let(:staff) { create(:user, account: account, role: 'staff') }

  let(:service_params) do
    {
      title: 'Test Offering',
      price: 50.00,
      duration_minutes: 30,
      description: 'Test service description',
    }
  end

  describe 'POST /api/v1/services' do
    it 'creates a service and an offering for the owner' do
      expect do
        post '/api/v1/services',
             params: { service: service_params },
             headers: auth_headers(owner)
      end.to change(Service, :count).by(1)
                                    .and change(UserService, :count).by(1)

      expect(response).to have_http_status(:created)

      service = account.services.find_by!(title: 'Test Offering')
      offering = owner.user_services.find_by!(service: service)

      expect(offering.price).to eq(service.price)
      expect(offering.price).to eq(50)
      expect(offering.user).to eq(owner)
      expect(offering.service).to eq(service)
    end

    it 'creates an owner offering for a free service' do
      post '/api/v1/services',
           params: { service: service_params.merge(price: 0) },
           headers: auth_headers(owner)

      expect(response).to have_http_status(:created)

      service = account.services.find_by!(title: 'Test Offering')
      offering = owner.user_services.find_by!(service: service)

      expect(service.price).to eq(0)
      expect(offering.price).to eq(0)
    end

    it 'does not automatically assign the service to staff' do
      staff

      post '/api/v1/services',
           params: { service: service_params },
           headers: auth_headers(owner)

      expect(response).to have_http_status(:created)

      service = account.services.find_by!(title: 'Test Offering')

      expect(service.user_services.count).to eq(1)
      expect(UserService.exists?(user: owner, service: service)).to be true
      expect(UserService.exists?(user: staff, service: service)).to be false
    end

    it 'does not assign the service to users from another account' do
      other_account = create(:account)
      other_owner = create(:user, account: other_account, role: 'owner')

      post '/api/v1/services',
           params: { service: service_params },
           headers: auth_headers(owner)

      expect(response).to have_http_status(:created)

      service = account.services.find_by!(title: 'Test Offering')

      expect(UserService.exists?(user: other_owner, service: service)).to be false
    end

    it 'does not create a service or offering when the title is blank' do
      expect do
        post '/api/v1/services',
             params: { service: service_params.merge(title: '') },
             headers: auth_headers(owner)
      end.not_to change(Service, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(owner.user_services.count).to eq(0)
    end

    it 'does not create a service or offering when the price is negative' do
      expect do
        post '/api/v1/services',
             params: { service: service_params.merge(price: -10) },
             headers: auth_headers(owner)
      end.not_to change(Service, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(owner.user_services.count).to eq(0)
    end

    it 'does not create another offering for a duplicate service title' do
      service = create(
        :service,
        account: account,
        title: 'Test Offering'
      )

      offering = create(
        :user_service,
        user: owner,
        service: service,
        price: 75
      )

      expect do
        post '/api/v1/services',
             params: { service: service_params },
             headers: auth_headers(owner)
      end.not_to change(Service, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(owner.user_services.count).to eq(1)
      expect(offering.reload.price).to eq(75)
    end

    it 'rolls back service creation when the owner offering cannot be saved' do
      allow_any_instance_of(UserService)
        .to receive(:user_and_service_must_belong_to_same_account) do |offering|
          offering.errors.add(:service, 'could not be assigned')
        end

      expect do
        post '/api/v1/services',
             params: { service: service_params },
             headers: auth_headers(owner)
      end.not_to change(Service, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(owner.user_services.count).to eq(0)
      expect(account.services.exists?(title: 'Test Offering')).to be false
    end

    it 'prevents staff from creating services and offerings' do
      expect do
        post '/api/v1/services',
             params: { service: service_params },
             headers: auth_headers(staff)
      end.not_to change(Service, :count)

      expect(response).to have_http_status(:forbidden)
      expect(staff.user_services.count).to eq(0)
    end
  end

  describe 'PATCH /api/v1/services/:id' do
    let(:service) do
      create(:service, account: account, price: 50)
    end

    it 'preserves provider-specific prices when the service price changes' do
      owner_offering = create(
        :user_service,
        user: owner,
        service: service,
        price: 60
      )

      staff_offering = create(
        :user_service,
        user: staff,
        service: service,
        price: 75
      )

      patch "/api/v1/services/#{service.id}",
            params: { service: { price: 100 } },
            headers: auth_headers(owner)

      expect(response).to have_http_status(:ok)
      expect(service.reload.price).to eq(100)
      expect(owner_offering.reload.price).to eq(60)
      expect(staff_offering.reload.price).to eq(75)
    end

    it 'does not create duplicate offerings when a service is updated' do
      offering = create(
        :user_service,
        user: owner,
        service: service,
        price: 50
      )

      expect do
        patch "/api/v1/services/#{service.id}",
              params: { service: { title: 'Updated Service' } },
              headers: auth_headers(owner)
      end.not_to change(UserService, :count)

      expect(response).to have_http_status(:ok)
      expect(service.reload.title).to eq('Updated Service')
      expect(offering.reload.price).to eq(50)
    end
  end
end
