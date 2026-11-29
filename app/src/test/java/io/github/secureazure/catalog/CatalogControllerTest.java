package io.github.secureazure.catalog;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.http.HttpStatus.NOT_FOUND;
import static org.springframework.http.HttpStatus.OK;

class CatalogControllerTest {

    private final CatalogController controller = new CatalogController("test-version");

    @Test
    void listsProducts() {
        assertThat(controller.products()).hasSize(3);
    }

    @Test
    void returnsMatchingProduct() {
        var response = controller.product(2);

        assertThat(response.getStatusCode()).isEqualTo(OK);
        assertThat(response.getBody()).isEqualTo(new CatalogController.Product(2, "Desk Lamp"));
    }

    @Test
    void returnsNotFoundForUnknownProduct() {
        assertThat(controller.product(999).getStatusCode()).isEqualTo(NOT_FOUND);
    }

    @Test
    void reportsConfiguredVersion() {
        assertThat(controller.version().version()).isEqualTo("test-version");
    }
}
