FactoryBot.define do
  factory :user do
    association :account
    first_name { 'Test' }
    last_name { 'User' }
    sequence(:email) { |n| "user#{n}@example.com" }
    role { 'owner' }
    password { 'test-password-123' }
    password_confirmation { 'test-password-123' }
    active { true }

    trait :staff do
      role { 'staff' }
    end

    trait :read_only do
      role { 'read_only' }
    end

    trait :inactive do
      active { false }
    end
  end
end
