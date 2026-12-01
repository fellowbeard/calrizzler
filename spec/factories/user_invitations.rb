FactoryBot.define do
  factory :user_invitation do
    association :account
    invited_by { association(:user, account: account, role: 'owner') }
    sequence(:email) { |n| "invited#{n}@example.com" }
    role { 'staff' }
    token_digest { SecureToken.generate[:digest] }
    expires_at { 2.days.from_now }
    accepted_at { nil }

    trait :expired do
      expires_at { 1.day.ago }
    end

    trait :accepted do
      accepted_at { 1.hour.ago }
    end
  end
end
