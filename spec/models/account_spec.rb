require 'rails_helper'

RSpec.describe Account, type: :model do
  it 'requires a valid timezone' do
    account = Account.new(business_name: 'Acme', timezone: 'Invalid/Timezone')

    expect(account).not_to be_valid
    expect(account.errors[:timezone]).to include('is not included in the list')
  end

  it 'accepts a valid timezone' do
    account = Account.new(business_name: 'Acme', timezone: 'America/New_York')

    expect(account).to be_valid
  end

  it 'requires a business name' do
    account = Account.new

    expect(account).not_to be_valid
    expect(account.errors[:business_name]).to include("can't be blank")
  end

  describe 'onboarding' do
    let(:account) { build(:account) }

    it 'does not require onboarding by default' do
      expect(account.onboarding_step).to be_nil
      expect(account).not_to be_onboarding_required
    end

    it 'requires onboarding when a step is assigned' do
      account.onboarding_step = 0

      expect(account).to be_onboarding_required
    end

    it 'accepts every defined onboarding step' do
      Account::ONBOARDING_STEPS.each_value do |step|
        account.onboarding_step = step

        expect(account).to be_valid
      end
    end

    it 'rejects negative onboarding steps' do
      account.onboarding_step = -1

      expect(account).not_to be_valid
      expect(account.errors[:onboarding_step]).to be_present
    end

    it 'rejects onboarding steps beyond completion' do
      account.onboarding_step = 7

      expect(account).not_to be_valid
      expect(account.errors[:onboarding_step]).to be_present
    end

    it 'calculates the next onboarding step' do
      (0..5).each do |step|
        account.onboarding_step = step

        expect(account.next_onboarding_step).to eq(step + 1)
      end
    end

    it 'returns nil after the completion step' do
      account.onboarding_step = 6

      expect(account.next_onboarding_step).to be_nil
    end

    it 'returns nil when onboarding is not required' do
      expect(account.next_onboarding_step).to be_nil
    end
  end
end
