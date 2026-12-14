require 'rails_helper'

RSpec.describe User, type: :model do
  let(:account) { Account.create!(business_name: 'Acme') }

  it 'requires an email' do
    user = account.users.new(first_name: 'Jane', last_name: 'Doe', role: 'owner', password: 'test-password-123',
                             password_confirmation: 'test-password-123')

    expect(user).not_to be_valid
    expect(user.errors[:email]).to include("can't be blank")
  end

  it 'requires unique email addresses' do
    account.users.create!(first_name: 'Jane', last_name: 'Doe', email: 'jane@example.com', role: 'owner',
                          password: 'test-password-123', password_confirmation: 'test-password-123')
    duplicate = account.users.new(first_name: 'Jane', last_name: 'Doe', email: 'jane@example.com', role: 'owner',
                                  password: 'test-password-123', password_confirmation: 'test-password-123')

    expect(duplicate).not_to be_valid
    expect(duplicate.errors[:email]).to include('has already been taken')
  end

  it 'only accepts allowed roles' do
    user = account.users.new(first_name: 'Jane', last_name: 'Doe', email: 'jane@example.com', role: 'invalid',
                             password: 'test-password-123', password_confirmation: 'test-password-123')

    expect(user).not_to be_valid
    expect(user.errors[:role]).to include('is not included in the list')
  end

  it 'knows when a user can write' do
    owner = account.users.create!(first_name: 'Owner', last_name: 'One', email: 'owner@example.com', role: 'owner',
                                  password: 'test-password-123', password_confirmation: 'test-password-123')
    staff = account.users.create!(first_name: 'Staff', last_name: 'One', email: 'staff@example.com', role: 'staff',
                                  password: 'test-password-123', password_confirmation: 'test-password-123')
    read_only = account.users.create!(first_name: 'Read', last_name: 'Only', email: 'read@example.com',
                                      role: 'read_only',
                                      password: 'test-password-123',
                                      password_confirmation: 'test-password-123')

    expect(owner.can_write?).to be true
    expect(staff.can_write?).to be true
    expect(read_only.can_write?).to be false
  end

  it 'identifies each role' do
    owner = build(:user, account: account, role: 'owner')
    staff = build(:user, account: account, role: 'staff')
    read_only = build(:user, account: account, role: 'read_only')

    expect(owner).to be_owner
    expect(owner).not_to be_staff
    expect(owner).not_to be_read_only
    expect(staff).to be_staff
    expect(staff).not_to be_owner
    expect(staff).not_to be_read_only
    expect(read_only).to be_read_only
    expect(read_only).not_to be_owner
    expect(read_only).not_to be_staff
  end

  describe 'password validation' do
    it 'rejects passwords shorter than 15 characters' do
      user = build(
        :user,
        password: 'short-password',
        password_confirmation: 'short-password'
      )

      expect(user).not_to be_valid
      expect(user.errors[:password]).to be_present
    end

    it 'accepts passwords of at least 15 characters' do
      user = build(
        :user,
        password: 'a' * 15,
        password_confirmation: 'a' * 15
      )

      expect(user).to be_valid
    end

    it 'requires password confirmation when creating a user' do
      user = build(:user, password_confirmation: nil)

      expect(user).not_to be_valid
      expect(user.errors[:password_confirmation]).to be_present
    end

    it 'rejects mismatched password confirmation' do
      user = build(
        :user,
        password: 'test-password-123',
        password_confirmation: 'different-password-123'
      )

      expect(user).not_to be_valid
      expect(user.errors[:password_confirmation]).to be_present
    end

    it 'rejects passwords exceeding 72 bytes' do
      user = build(
        :user,
        password: 'a' * 73,
        password_confirmation: 'a' * 73
      )

      expect(user).not_to be_valid
      expect(user.errors[:password]).to be_present
    end

    it 'allows profile updates without setting a new password' do
      user = create(:user)

      expect(
        user.reload.update(first_name: 'Updated')
      ).to be true
    end
  end

  describe 'normalization' do
    it 'normalizes personal information before saving' do
      user = create(
        :user,
        first_name: '  jane  ',
        last_name: '  doe  ',
        email: '  JANE@EXAMPLE.COM  ',
        phone: '5045551234'
      )

      expect(user.first_name).to eq('Jane')
      expect(user.last_name).to eq('Doe')
      expect(user.email).to eq('jane@example.com')
      expect(user.phone).to eq('(504) 555-1234')
    end

    it 'preserves number words in personal names' do
      user = create(:user, first_name: 'ten')

      expect(user.first_name).to eq('Ten')
    end

    it 'rejects invalid email addresses' do
      user = build(:user, email: 'invalid-email')

      expect(user).not_to be_valid
      expect(user.errors[:email]).to be_present
    end
  end
end
