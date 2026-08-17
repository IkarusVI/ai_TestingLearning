import {test, expect} from '@playwright/test';


test("ir a home e ir al primer producto", async({page})=>{


    await page.goto("https://beanywoodcafe.com/");

    //Products
    const allProducts = page.locator(".product-card__figure");

    const firstProduct = allProducts.nth(0);

    await firstProduct.click();


    await page.waitForTimeout(100000);
})