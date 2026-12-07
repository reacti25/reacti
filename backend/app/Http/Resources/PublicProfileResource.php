<?php

namespace App\Http\Resources;

use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * What one user may see of another: the friend profile screen.
 *
 * Name, username, photo and bio only, the way WhatsApp shows a contact's
 * name, photo and About. Email, phone and settings are deliberately left
 * out: this is served to any signed-in user, not just friends.
 *
 * @mixin User
 */
class PublicProfileResource extends JsonResource
{
    /**
     * Serialize the public part of the user.
     *
     * @param  Request  $request  The incoming HTTP request.
     * @return array<string, mixed> `id`, `full_name`, `first_name`,
     *                              `last_name`, `username`, `bio`, and
     *                              `avatar` (absolute URL, default image when unset).
     */
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'full_name' => trim($this->first_name.' '.$this->last_name),
            'first_name' => $this->first_name,
            'last_name' => $this->last_name ?? null,
            'username' => $this->username ?? null,
            'bio' => $this->bio ?? null,
            'avatar' => $this->avatar ? asset($this->avatar) : asset('default/default_image.jpg'),
        ];
    }
}
