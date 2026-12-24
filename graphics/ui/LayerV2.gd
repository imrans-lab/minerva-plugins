extends Control

@onready var texture_rect: TextureRect = %TextureRect

var image: Image:
	set(value):
		image = value
		_refresh_image_texture()


func _refresh_image_texture() -> void:
	if image == null or image.is_empty():
		texture_rect.texture = null
	elif texture_rect.texture is ImageTexture:
		(texture_rect.texture as ImageTexture).set_image(image)
	else:
		texture_rect.texture = ImageTexture.create_from_image(image)
