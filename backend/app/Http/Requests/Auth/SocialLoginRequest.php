<?php

namespace App\Http\Requests\Auth;

use App\Http\Requests\ApiFormRequest;

/**
 * Validates POST /api/social-login (sign in with Google or Apple).
 *
 * The first call carries the proof (and the name, when Apple told it to the
 * phone). When the answer says a sign-up is needed, the app calls again with
 * the birthday, the name and the chosen @name.
 */
class SocialLoginRequest extends ApiFormRequest
{
    /**
     * Get the validation rules that apply to the request.
     *
     * @return array<string, array<int, string>>
     */
    public function rules(): array
    {
        return [
            'provider' => ['required', 'string', 'in:google,apple'],
            'id_token' => ['required', 'string', 'max:8000'],
            // Apple only: lets us cancel the link when the account is deleted.
            'authorization_code' => ['exclude_unless:provider,apple', 'nullable', 'string', 'max:1000'],
            // The phone's own id, for the limit on accounts per phone.
            'device_id' => ['nullable', 'string', 'max:100'],
            // The age gate, the same as for email sign-up (UserRegisterRequest).
            'date_of_birth' => [
                'nullable',
                'date',
                'before_or_equal:'.now()->subYears(config('reacti.min_age'))->toDateString(),
            ],
            'first_name' => ['nullable', 'required_with:date_of_birth', 'string', 'min:2', 'max:100'],
            'last_name' => ['nullable', 'string', 'min:2', 'max:100'],
            // The writing rules and "is it free?" are UsernameService's.
            'username' => ['nullable', 'required_with:date_of_birth', 'string', 'max:100'],
        ];
    }

    /**
     * Get the messages a person can see in the app.
     *
     * @return array<string, string> "field.rule" => message.
     */
    public function messages(): array
    {
        return [
            'first_name.required_with' => 'First name is required.',
            'first_name.min' => 'First name must be at least 2 characters.',
            'last_name.min' => 'Last name must be at least 2 characters.',
            'username.required_with' => 'Please choose an @name.',
            'date_of_birth.date' => 'Please provide a valid date of birth.',
            'date_of_birth.before_or_equal' => 'You must be at least '.config('reacti.min_age').' to use Reacti.',
        ];
    }
}
